# Terms & Privacy Policy: what to confirm with a lawyer

The Terms & Conditions and Privacy Policy on the website (`website/src/content/legal/`) were written from the
product as it is today (mobile permissions and SDKs, backend data model, admin features). They contain a few
**decisions that are the owner's, not facts about the code**. Please confirm or change each one.

| Topic | What the documents say now | Where |
|---|---|---|
| Minimum age | 13, or the local minimum age for online consent if higher | Terms 2, Privacy 13 |
| Governing law and courts | The laws of India; courts of India (after trying to settle informally) | Terms 19 |
| Liability limit | Limited to what the user paid us in the previous 12 months, no fixed figure | Terms 17 |
| Legal entity | Written as "New Looks". No company name, registration or address (the site's `PUBLIC_COMPANY_*` settings are separate) | both |
| Grievance contact | The support email/phone from the site configuration is used as the grievance contact | Privacy 10, 17 |
| Data rights wording | Generic rights (access, correction, deletion, objection, portability, withdrawing consent) plus a note for India; no section numbers of any specific law | Privacy 10 |
| Retention | Described qualitatively (while the account exists; summary records and feedback kept without a link to the person; backups "until overwritten"). No fixed periods | Privacy 9 |
| Hosting location | Not stated; "may be processed in other countries" | Privacy 8 |
| Usage events | Described as something the app and servers *can* record. **The mobile app does not send any usage events today**; the backend only has the endpoint (`POST /usage/events`) | Privacy 2.2 |
| Ads | Google AdMob banner and interstitial ads, consent form where required, iOS tracking prompt | Privacy 6, Terms 10 |
| Referral feature | No cash value; abusive referrals may be reversed; feature may change or end | Terms 11 |
| Subscriptions | Bought and billed by Google Play / App Store; store rules govern renewal and refunds | Terms 9 |

## Keep them in step with the product

Update the documents (and the "last updated" date) when you:

- add an SDK or permission to the mobile app (analytics, crash reporting, location, microphone, contacts...);
- start sending usage events from the app, or upload anything other than the profile photo;
- change what account deletion removes (`backend/app/services/users.py`);
- add a payment method outside the app stores, or a paid feature that is not a store subscription;
- move the backend or database to another provider or region.

`website/test/legal.test.js` fails for several of these (new mobile dependency, new Android permission, deletion
behaviour changed), so a change cannot slip through unnoticed.
