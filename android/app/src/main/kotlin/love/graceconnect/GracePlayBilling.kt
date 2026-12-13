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
    private companion object {
        const val ONE_MONTH_TRIAL = "one-month-free"
    }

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
                    if (product == null || plan == null) {
                        result.error("invalid_product", "Missing Google Play product.", null)
                    } else if (call.method == "catalog") {
                        queryOffer(product, plan, result) { _, offer ->
                            result.success(mapOf(
                                "price" to offer.pricingPhases.pricingPhaseList.last().formattedPrice,
                                "trial" to (offer.offerId == ONE_MONTH_TRIAL),
                            ))
                        }
                    } else {
                        val accountId = call.argument<String>("accountId")
                        val checkoutId = call.argument<String>("checkoutId")
                        if (accountId == null || checkoutId == null || purchaseResult != null) {
                            result.error("checkout_unavailable", "Google Play checkout is unavailable.", null)
                        } else {
                            val trial = call.argument<Boolean>("trial") == true
                            queryOffer(product, plan, result, trial) { details, offer ->
                                if (purchaseResult != null) {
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

    private fun queryOffer(
        product: String,
        plan: String,
        result: MethodChannel.Result,
        trial: Boolean? = null,
        onOffer: (ProductDetails, ProductDetails.SubscriptionOfferDetails) -> Unit,
    ) = whenConnected(result) {
        val query = QueryProductDetailsParams.newBuilder()
            .setProductList(listOf(
                QueryProductDetailsParams.Product.newBuilder()
                    .setProductId(product).setProductType(BillingClient.ProductType.SUBS).build()
            ))
            .build()
        client.queryProductDetailsAsync(query) { response, catalog ->
            activity.runOnUiThread {
                val details = catalog.productDetailsList.firstOrNull()
                if (response.responseCode != BillingClient.BillingResponseCode.OK || details == null) {
                    billingError(result)
                    return@runOnUiThread
                }

                val offers = details.subscriptionOfferDetails.orEmpty().filter {
                    it.basePlanId == plan &&
                        it.pricingPhases.pricingPhaseList.lastOrNull()?.billingPeriod == "P1M"
                }
                val freeTrial = offers.firstOrNull { offer ->
                    val phases = offer.pricingPhases.pricingPhaseList
                    offer.offerId == ONE_MONTH_TRIAL && phases.size == 2 &&
                        phases.first().billingPeriod == "P1M" &&
                        phases.first().priceAmountMicros == 0L
                }
                val paidPlan = offers.firstOrNull { it.offerId == null }
                val offer = when (trial) {
                    true -> freeTrial
                    false -> paidPlan
                    null -> freeTrial ?: paidPlan
                }
                if (offer == null) {
                    result.error(
                        "offer_unavailable",
                        "This Google Play offer is unavailable. Refresh and try again.",
                        null,
                    )
                } else {
                    onOffer(details, offer)
                }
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
