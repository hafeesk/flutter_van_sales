# Van Sales — Flutter app for ERPNext

An offline-first van sales app for ERPNext v15 and v16. It has four screens, matching the mockup: **Today** (route and KPIs), **Sell** (Sales Invoice), **Stock** (van warehouse) and **Collect** (Payment Entry).

## How it works
- Needs the companion Frappe app **van_sales** installed on the ERPNext site ([hafeesk/frappe_van_sales](https://github.com/hafeesk/frappe_van_sales)).
- **Login:** the site URL plus the user's normal ERPNext **email/username and password**. The `van_sales` app checks the password, then returns API credentials that are kept in the phone's secure storage, so the login doesn't expire like a browser session. The van (**POS Profile**) is picked automatically from the profiles assigned to the user; if there are several, the user chooses one.
- **Pull:** one call to `van_sales.api.bootstrap` caches customers, credit limits, items, prices, barcodes, van stock and open invoices on the phone (Hive).
- **Push:** the offline queue goes up in order with `van_sales.api.push`. It creates and submits Sales Invoices (update stock), Payment Entries and Material Requests. A `van_sales_id` field on each document means a retried sync never creates duplicates.
- Sync runs on launch, every 5 minutes, when the network returns, and on pull-to-refresh. A document the server rejects shows under **Needs attention** on the Today screen.

## How a sale works (friendly flow)
- **Home** shows the next shop on the route with one big **Start sale** button, today's progress, and four tiles: New sale, Collection, Van stock, End my day.
- **Collection** is one simple form: choose the customer (shows what they owe), amount (pre-filled with the full balance), how they paid, then **Confirm**. No invoice to pick: the money is applied to the oldest invoices first, and anything extra stays on the customer account as an advance. Works offline; a payment receipt can be printed after.
- **Item groups with pictures:** on the Items step every item group is shown down the left side with the image attached to the Item Group in ERPNext (coloured initials when none), its item count and a blue number for what is already in the order. Search finds items in every group.
- **Delete before sync:** on the Sync screen every waiting or refused sale, payment, refill request or visit has a bin button. Deleting a sale puts its items back on the van and also deletes the payment collected for it. Shift open/close can't be deleted.
- **Draft or submit:** on Review, *Pays now* / *Add to their account* submit the invoice; *Save as draft* sends it to ERPNext as a Draft (no stock, no payment, not in today's totals) to be submitted later — in ERPNext or from the app: ⋮ › *Draft invoices* (or Invoices › Drafts) › open › **Submit invoice**, or **Edit items / quantities** to change it and save again (as draft, or submit by choosing Pays now / Add to their account). Drafts print with "DRAFT — NOT SUBMITTED".
- **Items & Review:** on the Items step tap to add and use − / +. On **Review** each line has Qty × Price boxes: the price can be changed when POS Profile › *Allow User to Edit Rate* is ticked (shown in blue, with the list price and *reset*); otherwise it is locked.
- **Invoice print layout:** supermarket-style Tax Invoice — company, address & phone (Company › Address), TRN, "Tax Invoice  فاتورة ضريبية", bill no. / date, van / salesman / customer (+ customer TRN), DESCRIPTION · QTY · PRICE (excl. VAT) · TOTAL (incl. VAT) with barcode and VAT per line, settlement, items / qty, bill / paid / balance and a Tax Details box.
- **Van invoices only:** the Invoices list, reprints and change notices show only invoices made in the van app (and what ERPNext later did to them — cancelled, amended, paid). Invoices created directly in ERPNext are not brought into the app; customer balances still include them so collection amounts are right.
- **Deleted / cancelled in ERPNext:** if a van invoice or payment is deleted or cancelled in ERPNext, the app marks it (red *Deleted in ERPNext* / *Cancelled*) and drops it from today's dashboard, reports, shift totals and customer balances, with a notice on Home.
- **Home:** blue hero header with today's sales, a shops-visited ring and status chips (collected, sync, GPS), then 6 colourful action tiles each with a live hint (who owes, low stock, invoices, shops). No-sale visits: ⋮ › Full route list › long-press a shop.
- **New customer:** on the first step of a sale tap **New customer** (or "Add … as new customer" when the search finds nobody): name, mobile, TRN, address, city. You can sell to them at once, even offline; ERPNext creates the Customer (with contact and address) on the next sync, in the van's territory.
- **All items, no stock check:** every sales item is shown in POS and can be sold whatever the van balance (the balance is only shown). ERPNext needs *Stock Settings › Allow Negative Stock* for such sales to submit.
- **Items step:** list view only (fast: stock and documents are cached, only the tapped row redraws). Tap the quantity number (or long-press an item) to type a quantity. Item groups in the left side bar with their pictures (blue number = items in the order), plus a group button next to the item name/code search and the Scan button. **Most sold** at the top shows the whole company's best sellers of the last 30 days from ERPNext (refreshed with each full sync), ranked, with how many were sold.
- **My reports** count only documents made in the van app by this driver (or with the driver's Sales Person on the invoice). Customer lists no longer show how much each customer owes.
- **Report details:** on My reports tap Sold, Collected, Credit given, Shops visited or a best seller to see the invoices / payments / visits behind the number (offline: from this phone). Tap an invoice to see its items, totals and status and print the invoice or delivery note; tap a payment to see how it was paid, which invoices it cleared and print the receipt.
- **Licence:** each phone sends a random phone ID; the ERPNext site checks it with the provider's licence server. When the licence is ending a yellow banner shows; when it's not valid a red banner shows and New sale / Collect are stopped (already-saved sales still sync).
- **Print preview:** invoices, delivery notes and payment receipts open a preview first (exactly what the printer will print, 58 or 80 mm, zoomable). Pick invoice / delivery note / both, set copies, then **Print**. Turn it off in ⋮ › Printer › *Show preview before printing*.
- **A sale is 4 steps:** 1 Customer → 2 Items → 3 Review → 4 Pay.
  - Customers show plain-language status: *Can buy on credit*, *Overdue — collect first*, *Over credit limit*.
  - On Review, the driver chooses **Pays now** or **Add to their account**. The credit option is blocked when the customer has no credit left.
  - On Pay, the driver chooses Cash, Card or Cheque. For cash, quick-amount buttons show the change to give.
- **ERPNext number:** Sale complete shows the ERPNext **Invoice no** (and Collection the **Receipt no**) as soon as the sync returns it; auto-print waits a few seconds for it so the receipt carries the ERPNext number (offline it prints the phone number VS-…).
- **Sale complete** prints the receipt automatically (with Print again), can send the receipt on WhatsApp, and offers **Next customer**.
- **End my day** is a checklist: everything saved, then count each payment mode against the expected amount, then close the shift.

## Car wash mode (POS Profile › Van App Mode = Car wash)
- Home: **New wash** (straight to services for the walk-in customer = POS Profile *Customer*), **Account customer** (fleets / companies, credit allowed), **Find vehicle** (plate history), Collection, reports, End my day.
- Check-the-order step asks the **plate number** (required), **vehicle type** and **washer** (lists from the POS Profile); **Last washes** shows the plate's history. Saved on the Sales Invoice (*Vehicle No / Type / Washer*), printed on the receipt, shown in Invoices.
- Use non-stock service items for washes; van stock labels and the end-of-day count are hidden.

## UAE e-invoicing (⋮ › E-invoices)
- Uses the site's **einvoice_erpgulf** app (your ASP, e.g. Amaudit). POS Profile **Van E-Invoice**: *Off*, *Auto on sync* (each van invoice / return is queued to the ASP as soon as it syncs), *Manual from app*.
- **Invoice details** show the e-invoice status (Not sent / Queued / Sent / Reported / Rejected / Failed), Document ID and FTA reporting status, with **Send e-invoice** and **Status** (asks the ASP). The **E-invoices** screen lists all van invoices and credit notes with filters, **Send all unsent** and refresh.
- The receipt prints the e-invoice Document ID once known. New customers take **TRN (15 digits)**, **trade licence** and **emirate**. Returns can set the credit note reason (POS Profile *Van Credit Note Reason Code*).

## Sales return, damaged stock, stock count (⋮ menu and Van stock ⋮)
- **Sales return:** pick the customer, then one of their van invoices (qty limited to what is still returnable) or *Without invoice*. Each line **Good** (back on the van) or **Damaged** (to the POS Profile's *Van Damaged Warehouse*). Reason, then **Credit to account** or **Pay back** by a payment mode. Becomes a Sales Invoice return (credit note); pay back adds a Pay Payment Entry. Works offline.
- **Damaged stock:** damaged / expired items in the van → Stock Entry (Material Transfer to the damaged warehouse, or Material Issue write-off when none is set), with reason.
- **Stock count (end of day):** counted vs expected per item, short / over in qty and value, filters (not counted, differences), "Rest as expected", note for the office. POS Profile *Van Stock Count Variance*: **Adjust stock** (submitted Stock Reconciliation), **Supervisor review** (Draft), **Record only** (comment on the shift). Close shift prompts for the count.
- Shift totals subtract returns and cash refunds.

## Opening / closing entry & date reports (⋮ menu)
- **Opening entry:** shows the open POS Opening Entry (number or "waiting for signal", start time, van, warehouse, opening amounts) with a shortcut to **Closing entry (End my day)**.
- **Daily sales report:** From–To dates (Today, Yesterday, Last 7 days, This month or pick dates): total, paid now, on credit, VAT, totals by day and every invoice (tap to open/print). Works offline from the phone.
- **Stock sales report:** item-wise van warehouse movement from the Stock Ledger — opening, loaded, sold (qty and value), returns, other out, closing — with search. Needs signal.
- **Payment collection report:** payments collected, totals per payment mode and per day, and every payment (tap for receipt). Works offline from the phone.
- Also linked from **My reports**. Needs the matching `van_sales` app update (`daily_sales_report`, `stock_sales_report`, `collection_report`).

## Item stock search (Van stock screen)
- Search any item by name, code, item group or barcode, or tap **Scan**. The search covers all items, not only the ones on the van.
- Each result shows the quantity on the van, a stock bar and today's sales.
- Tap an item to see its price, van stock, sold today, and **live stock in the company's other warehouses**, which needs signal. **Ask depot for this** sends a Material Request for the chosen quantity.

## Reports & GPS tracking
- **My reports** (Home tile): Today, This week or This month, showing:
  - Sold (with % change against the previous period), Collected, Credit given, Shops visited, No-sale visits
  - sales by day and best sellers

  The data comes from ERPNext (`my_report`). Offline, Today is worked out from the phone.
- **Who owes me:** the total your customers owe, split into not due, 1–30 days late and 30+ days late, most late first, with **Collect** on each.
- **GPS only during an open shift:**
  - After the first shift opens, the app explains why it needs location, then shows Android's permission prompt.
  - While the shift is open, a point is recorded about every 2 minutes or 50 m. Android shows a "Recording your route" notification, which keeps it working in the background.
  - Tracking stops when the shift closes.
- **Visits:** every sale, standalone payment and **No sale** (Home › No sale, with a reason) is saved as a **Van Visit** in ERPNext with its location. Route points are sent in batches as **Van GPS Point** records. Both work offline and sync later.
- **Route map:** shows today's path on OpenStreetMap, numbered visits (green = sale, teal = payment, amber = no sale), km driven, time on the road, shops visited and a visit timeline.

## Works offline
Everything a driver does is saved on the phone first and sent to ERPNext in order when there is signal:

| Action | Without signal |
|---|---|
| Sales, credit sales, payments | Saved and printed. Each sale is sent as a Sales Invoice and each payment as a Payment Entry when online |
| Refill / reload requests | Saved, then sent as a Material Request |
| **Open shift** | The shift starts on the phone straight away. The POS Opening Entry is created when online, with the phone's start time |
| **Close shift** | Totals are worked out on the phone and the counted cash is entered as usual. The POS Closing Entry is created when online, after every sale from that shift |
| Item stock search | Van stock works offline. Stock in other warehouses needs signal |

- Pictures, customers, items, prices and stock are cached, so the app opens and sells without signal.
- Only the **first sign-in** needs internet.
- Tap the status chip on Home to open **Sync**. It shows what is waiting (in the order it will be sent), anything ERPNext refused (with Remove), when the app last reached ERPNext, and a **Sync now** button.
- The app's shift state isn't overwritten by the server while an offline open or close is still waiting to sync.

## Live sync
- **While the app is open** it calls `van_sales.api.delta` every **20 seconds**. That call returns only what changed in ERPNext since the last one: invoices, payments (via invoice outstanding amounts), van stock, prices, items, the route's customers and credit limits, and whether the shift is still open.
- Anything saved on the phone is pushed **immediately**, and again on the next tick if there was no signal.
- When the phone gets signal back or the app comes back to the screen, it catches up straight away. A full refresh runs every 10 minutes.
- Home shows **Live · all saved** when the last check succeeded within the past 90 seconds, otherwise **All saved · offline** or **N waiting for signal**.
- In the background, the app does not poll, to save battery and data.

## Changes made in ERPNext
Every sync asks ERPNext which Sales Invoices were created or changed since the last check (`van_sales.api.changes`).
- **Invoices made in the van** keep their phone copy in step with ERPNext: number, items, totals, paid or unpaid, and cancelled. Today's sales leave out cancelled invoices. If an invoice is amended in ERPNext, the phone follows the new version.
- **Invoices made in ERPNext** for the route's customers (including returns and credit notes) appear marked **From ERPNext**.
- Each change (cancelled, amount or items changed, amended, new invoice or return created) shows on Home as *"N invoice updates from ERPNext"*.
- **⋮ › Invoices** lists everything, with filters (From van, From ERPNext, Changed), the current status (Paid, Partly paid, Unpaid, Cancelled, Return, Waiting to sync), and a print button that prints the current ERPNext version.

## Item selection (step 2)
- **Three layouts:** large grid, compact grid and list, switched with the icons next to the search box. The phone remembers each driver's choice.
- **Filtering:** item group chips (with the group's picture and an item count), plus search and barcode scan.
- **Pictures:** each item shows its **Item › Image**. If it has none, it shows its **Item Group › Image**, then the nearest parent group's image, then the item's first letter. Pictures are cached on the phone, so they still show offline.
- **Cart:** the footer shows totals and three buttons: Cart (edit quantities), On credit, and Pay (opens the Collect tab).

## Printing receipts (Bluetooth thermal printer)
1. Pair the printer in Android **Settings › Bluetooth**. Any 80mm or 58mm ESC/POS printer works, for example the Epson TM-P80II.
2. In the app, go to **⋮ › Printer**: choose the printer, the paper width, *Print after each invoice* and the number of copies, then tap **Test print**.
3. Each POS invoice prints automatically when you tap **On credit** or **Pay**. If the printer is off, the sale is still saved; use **⋮ › Reprint last invoice** afterwards.

The receipt shows:
- company name, VAT number and phone
- "Tax invoice" in English and Arabic
- invoice number (or a local number until it syncs), date, customer, salesman, van and terms
- items, net total, VAT and total
- a footer: set **POS Profile › Van Receipt Footer** in ERPNext; Arabic works

**Delivery note:**
- It shows the items and quantities with no prices, the invoice number, customer, driver and van, and "Received by" and signature lines (English and Arabic).
- In **⋮ › Printer › What to print after a sale**, choose **Invoice**, **Delivery note** or **Both**.
- You can also print either one at any time: from Sale complete (Print ▾), from **⋮ › Invoices** (Invoice / Delivery note buttons), or with **⋮ › Reprint last delivery note**.

The receipt is printed as an image, so Arabic text and any font print correctly even on cheap printers.

## Signing out with unsent items
Sign out (⋮ › Sign out) works even when items are not sent yet:
- **Keep & sign out:** the unsent sales, payments, visits and route points stay on the phone, set aside for that driver. They are sent automatically, in order, the next time the **same driver signs in on this phone**. They are never sent under another driver's login.
- **Delete them & sign out:** the items are removed, after a second confirmation.
- If another driver signs in, the Sync screen shows how many kept items belong to someone else, with a Delete option.
- An open shift stays open in ERPNext after sign-out.

## Remember my login
On the sign-in screen, **Remember my login** (on by default) saves the site URL, username, route and password in the phone's secure storage (Android Keystore). They stay after **Sign out**, so next time the driver just taps **Sign in**. **Forget saved login** removes the username, password and route from the phone and keeps only the site address.

## Shifts (POS Opening / Closing Entry)
- After sign-in, the driver must **open a shift**. This creates and submits a **POS Opening Entry** for the signed-in user and the van's POS Profile, with an opening amount (cash float) per payment mode. If the user already has an open shift, it is picked up automatically.
- Every invoice and payment is linked to that shift (field `van_pos_opening_entry`). Documents made offline keep their shift.
- **Close shift** (⋮ menu on the Today screen):
  1. The app first syncs everything, then shows invoices, sales, collected and credit totals for the shift, and the expected amount per payment mode.
  2. The driver enters the counted amounts.
  3. The app creates a **POS Closing Entry** with the counted, expected and difference amounts, and submits it. If ERPNext refuses the submit, the entry is kept as a draft for the accounts team.

## ERPNext setup
1. Install the `van_sales` Frappe app (see its README).
2. **User:** give each driver the **Van Sales User** role. They sign in with their normal ERPNext password; no API keys need to be generated by hand.
3. **POS Profile per van:** set the van warehouse, a selling price list, a tax template and payment modes (each Mode of Payment needs a default account). Add the driver under *Applicable for Users*.
4. **Route (optional):** use the customers' **Territory** as the route name.
5. **Credit limits:** Customer › Credit Limit. ERPNext enforces them when the invoice is submitted.

## Install on an Android phone or tablet (no PC needed)
GitHub builds the APK automatically on every push to `main` (workflow **Build Android APK**; you can also start it from Actions › Run workflow).
1. On the tablet, open **github.com/hafeesk/flutter_van_sales/releases** › **Latest APK** and tap `van_sales.apk`. The repo must be public for this; if it is private, download it from the workflow run's Artifacts instead.
2. Allow *Install unknown apps* for the browser when Android asks, then install. Works on Android 6 and newer, including Android 13 tablets.

The APK is signed with a debug key: fine for your own devices. Use a proper release key before publishing to Play Store.

## Build
```bash
flutter create --org com.yourco --platforms android,ios .   # generates the android/ios folders
flutter pub get
flutter run
```
- **Android**: add `<uses-permission android:name="android.permission.INTERNET"/>` to `android/app/src/main/AndroidManifest.xml`. Release builds need it.
- **iOS**: add `NSCameraUsageDescription` to `ios/Runner/Info.plist`. The barcode scanner needs it.
- Requires Flutter 3.27 or newer.

## Next steps (not included yet)
- Bluetooth thermal receipt printing (for example with `print_bluetooth_thermal` or `esc_pos_utils_plus`).
- Sales returns (a credit note: Sales Invoice with `is_return=1`).
- End-of-day unload (a Stock Entry from the van back to the main warehouse).
- GPS check-in on each visit.
- Batch and expiry tracking.
- Storing the API secret in `flutter_secure_storage`.
