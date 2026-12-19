package love.graceconnect

import android.app.Activity
import com.android.billingclient.api.BillingClient
import com.android.billingclient.api.BillingClientStateListener
import com.android.billingclient.api.BillingFlowParams
import com.android.billingclient.api.BillingResult
import com.android.billingclient.api.PendingPurchasesParams
import com.android.billingclient.api.ProductDetails
import com.android.billingclient.api.Purchase
import com.android.billingclient.api.QueryProductDetailsParams
import com.android.billingclient.api.QueryPurchasesParams
import io.flutter.plugin.common.MethodChannel

internal class GracePlayBilling(
    private val activity: Activity,
    private val channel: MethodChannel,
) {
    private var purchaseResult: MethodChannel.Result? = null
    private var connected = false
    private var connecting = false
    private val connectionWaiters = mutableListOf<(Boolean) -> Unit>()

    private val client = BillingClient.newBuilder(activity)
        .setListener { result, purchases ->
            activity.runOnUiThread {
                val callback = purchaseResult ?: return@runOnUiThread
                purchaseResult = null
                when (result.responseCode) {
                    BillingClient.BillingResponseCode.OK ->
                        callback.success(purchases.orEmpty().map(::purchaseData))
                    BillingClient.BillingResponseCode.USER_CANCELED ->
                        callback.success(emptyList<Map<String, Any>>())
                    else -> billingError(callback)
                }
            }
        }
        .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build())
        .enableAutoServiceReconnection()
        .build()

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "catalog", "purchase" -> {
                    val product = call.argument<String>("productId")
                    val plan = call.argument<String>("basePlanId")
                    if (product == null || (call.method == "purchase" && plan == null)) {
                        result.error("invalid_product", "Missing Google Play product.", null)
                    } else if (call.method == "catalog") {
                        queryOffers(product, result) { _, offers ->
                            result.success(offers.map { offer ->
                                mapOf(
                                    "basePlanId" to offer.basePlanId,
                                    "offerId" to offer.offerId,
                                    "price" to offer.pricingPhases.pricingPhaseList.last().formattedPrice,
                                )
                            })
                        }
                    } else {
                        val accountId = call.argument<String>("accountId")
                        val checkoutId = call.argument<String>("checkoutId")
                        if (accountId == null || checkoutId == null || purchaseResult != null) {
                            result.error("checkout_unavailable", "Google Play checkout is unavailable.", null)
                        } else {
                            val offerId = call.argument<String>("offerId")
                            val price = call.argument<String>("price")
                            queryOffers(product, result) { details, offers ->
                                // Never substitute a paid offer if trial eligibility changes.
                                val offer = offers.singleOrNull {
                                    it.basePlanId == plan && it.offerId == offerId &&
                                        it.pricingPhases.pricingPhaseList.last().formattedPrice == price
                                }
                                if (offer == null) {
                                    result.error("offer_changed", "Google Play offers changed. Refresh and try again.", null)
                                } else if (purchaseResult != null) {
                                    result.error("checkout_busy", "Google Play checkout is already open.", null)
                                } else {
                                    val request = BillingFlowParams.newBuilder()
                                        .setObfuscatedAccountId(accountId)
                                        .setObfuscatedProfileId(checkoutId)
                                        .setProductDetailsParamsList(listOf(
                                            BillingFlowParams.ProductDetailsParams.newBuilder()
                                                .setProductDetails(details)
                                                .setOfferToken(offer.offerToken)
                                                .build()
                                        ))
                                        .build()
                                    purchaseResult = result
                                    val response = client.launchBillingFlow(activity, request)
                                    if (response.responseCode != BillingClient.BillingResponseCode.OK) {
                                        purchaseResult = null
                                        billingError(result)
                                    }
                                }
                            }
                        }
                    }
                }
                "restore" -> whenConnected(result) {
                    client.queryPurchasesAsync(
                        QueryPurchasesParams.newBuilder()
                            .setProductType(BillingClient.ProductType.SUBS).build()
                    ) { response, purchases ->
                        activity.runOnUiThread {
                            if (response.responseCode == BillingClient.BillingResponseCode.OK) {
                                result.success(purchases.map(::purchaseData))
                            } else billingError(result)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun whenConnected(result: MethodChannel.Result, operation: () -> Unit) {
        if (connected || client.isReady) {
            operation()
            return
        }
        connectionWaiters.add { ready -> if (ready) operation() else billingError(result) }
        if (connecting) return
        connecting = true
        client.startConnection(object : BillingClientStateListener {
            override fun onBillingSetupFinished(response: BillingResult) {
                activity.runOnUiThread {
                    connecting = false
                    connected = response.responseCode == BillingClient.BillingResponseCode.OK
                    val waiters = connectionWaiters.toList()
                    connectionWaiters.clear()
                    waiters.forEach { it(connected) }
                }
            }

            // The client reconnects itself on the next billing operation.
            override fun onBillingServiceDisconnected() = Unit
        })
    }

    private fun queryOffers(
        product: String,
        result: MethodChannel.Result,
        onOffers: (ProductDetails, List<ProductDetails.SubscriptionOfferDetails>) -> Unit,
    ) = whenConnected(result) {
        val query = QueryProductDetailsParams.newBuilder()
            .setProductList(listOf(
                QueryProductDetailsParams.Product.newBuilder()
                    .setProductId(product).setProductType(BillingClient.ProductType.SUBS).build()
            ))
            .build()
        client.queryProductDetailsAsync(query) { response, catalog ->
            activity.runOnUiThread {
                val details = catalog.productDetailsList.singleOrNull { it.productId == product }
                if (response.responseCode == BillingClient.BillingResponseCode.OK && details != null) {
                    val offers = details.subscriptionOfferDetails.orEmpty().filter { offer ->
                        val period = when (offer.basePlanId) {
                            "monthly" -> "P1M"
                            "quarterly" -> "P3M"
                            "annual" -> "P1Y"
                            else -> return@filter false
                        }
                        val phases = offer.pricingPhases.pricingPhaseList
                        val paid = phases.lastOrNull() ?: return@filter false
                        val first = phases.first()
                        val eligible = when (offer.offerId) {
                            null -> phases.size == 1
                            "one-month-free" -> phases.size == 2 &&
                                first.priceAmountMicros == 0L && first.billingPeriod == "P1M" &&
                                first.billingCycleCount == 1 &&
                                first.recurrenceMode == ProductDetails.RecurrenceMode.FINITE_RECURRING
                            else -> false
                        }
                        eligible && paid.billingPeriod == period && paid.priceAmountMicros > 0 &&
                            paid.recurrenceMode == ProductDetails.RecurrenceMode.INFINITE_RECURRING
                    }
                    onOffers(details, offers)
                } else billingError(result)
            }
        }
    }

    private fun purchaseData(purchase: Purchase): Map<String, Any> = mapOf(
        "token" to purchase.purchaseToken,
        "products" to purchase.products,
        "pending" to (purchase.purchaseState == Purchase.PurchaseState.PENDING),
    )

    private fun billingError(result: MethodChannel.Result) {
        result.error("play_unavailable", "Google Play could not complete this request.", null)
    }

    fun close() {
        channel.setMethodCallHandler(null)
        purchaseResult = null
        connectionWaiters.clear()
        client.endConnection()
    }
}
