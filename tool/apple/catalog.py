"""Generate only offline StoreKit fixtures, never App Store Connect prices."""
from pathlib import Path
import json, csv, sys, io, re

root = Path(__file__).resolve().parents[2]
model = (root/'lib/models/church_subscription_management.dart').read_text()
tiers = re.findall(r"code: '(tier_\d+_\d+)'",model)
assert len(tiers)==10
prices=json.loads((root/'docs/apple/play-jm-usd.json').read_text())
assert len(prices)==25
products=[]
table=io.StringIO()
writer=csv.writer(table,lineterminator='\n')
writer.writerow(['product_id','tier','period','eligible_trial','group','play_jm_usd_reference'])
for level,tier in enumerate(tiers):
    for term,period in [('monthly','P1M'),('quarterly','P3M'),('annual','P1Y')]:
        lo,hi=tier.split('_')[1:]
        if term=='annual' and int(hi)>300: continue
        pid=f'love.graceconnect.{tier}.{term}'
        title=f'{lo}–{hi} members · {term}'
        writer.writerow([pid,tier,period,'P1M','Church access',prices[tier+'.'+term]])
        # Confirm Apple price points and storefront parity before activation.
        products.append(dict(adHocOffers=[],codeOffers=[],displayPrice=prices[tier+'.'+term],familyShareable=False,
          groupNumber=10-level,internalID=str(80000+len(products)),
          introductoryOffer=dict(internalID=str(90000+len(products)),numberOfPeriods=1,
               paymentMode='free',subscriptionPeriod='P1M'),
          localizations=[dict(description='Church access for the selected membership range.',displayName=title,locale='en_US')],
          productID=pid,recurringSubscriptionPeriod=period,referenceName=title,subscriptionGroupID='46001',type='RecurringSubscription'))
assert len(products)==25
config=dict(identifier='B6395C9C',nonRenewingSubscriptions=[],products=[],
            settings={'_locale':'en_US','_storefront':'USA','_failTransactionsEnabled':False},
            subscriptionGroups=[dict(id='46001',localizations=[],
                             name='Church access',subscriptions=products)],version={'major':3,'minor':0})
for name,data in [('docs/apple/products.csv',table.getvalue()),('ios/GraceConnect.storekit',json.dumps(config,indent=2,ensure_ascii=False)+'\n')]:
    if '--check' in sys.argv:
        assert (root/name).read_text()==data,name
    else:
        (root/name).write_text(data)
print('25 local products verified')
