# Changelog

## v19 · Stripe billing
- **Checkout.** Upgrade/Switch on Membership opens Stripe Checkout for the plan, monthly or yearly (yearly = two months free). Veterinary and stallion listings bill per person; barn plans bill per barn and only its owner can change them.
- **Manage billing** opens Stripe's portal: change card, switch plans, cancel, download invoices.
- **The plan is what Stripe says.** A webhook writes every subscription change into `subscriptions` in Supabase; the app reads from there. Adding a mare past the plan's horse limit sends you to Membership. The Vet portal needs a live Veterinary plan.
- Off until switched on: `billing: false` in `config.js` keeps today's behaviour (every plan free). Setup steps in README → Billing.

## v18 · Veterinarians join on their own plan
- **Vet sign-up.** Join now offers **Veterinarian** beside Mare owner and Stallion owner: name, clinic, town, licence number. A vet account lands in the Vet portal after confirming its email.
- **Veterinary plan**: $89.99 a month or $899 a year, unlimited barns and mares. Shown on the pricing page and on the vet's Membership page. Billing starts at launch.
- **Add a barn from the Vet portal.** The vet enters a barn's code and the request goes to that barn's owner, who approves it on the Team page; the barn's mares then appear in rounds. Barns waiting on approval are listed with a Cancel button.
- A vet's own clinic (created on sign-up so the account has a home) is hidden from rounds while it holds no mares.
- Members & inquiries shows veterinarians as their own type and counts them.

## v17 · New brand: the Marebook wordmark, navy and teal
- **Logo.** The horizontal Marebook wordmark (mare and foal, with the three-cell embryo in the second O) is now the logo everywhere: header, footer, log-in, install card, browser tab, home-screen icon and link previews. It is drawn as vector artwork, so it stays sharp at any size, and it turns white on dark backgrounds. Logo files for other uses are in `icons/` (`marebook-logo.svg`, `marebook-logo-white.svg`).
- **Colours.** The whole app moved from black, teal and gold to the logo's navy and teal: buttons, rings, the foaling wheel, calendar, chips and the frosted-glass, light and dark themes.
- **Header.** A light bar that carries the full-colour logo (navy in dark mode).
- **Type.** Headings and figures use Montserrat, the weight of the wordmark; text stays in Manrope.
- **App icon.** White mare and teal foal on navy. Phones that already installed Marebook pick up the new icon when the app is reinstalled.
- **Find by photo.** On the mare roster, "Find by photo" takes a picture of a horse in the barn and opens the matching record. It compares against every mare, foal and stallion that has a profile photo (markings, colour, build), so add a clear photo to each horse. Runs on the site's AI key, like the card reader (`netlify/functions/find-horse.mjs`).
- **Plans.** No free tier. Bronze $14.99 (10 horses), Silver $29.99 (35), Gold $59.99 (100), Platinum $99.99 (unlimited). Accounts saved on the old free tier show as Bronze.
- Fixed: "Purchase shipment" and "Stallion profile" did nothing on a stallion's page and on a mare's breeding card.

## v16 · The ring, a new front page, a vet portal built for rounds
- **The ring.** Every mare is drawn as a ring with an orb, like the logo. A pregnant mare's ring fills toward day 340, with the foaling window (day 320 on) in gold. An open mare's ring is her heat cycle, with the heat window in gold. The orb is today.
  - **Home** opens with the herd as a row of rings, most urgent first: close to foaling, in heat, then by due date. Tap one to open her.
  - **Mare profile** shows her ring with the due date, days to go and the next step.
  - **Horses** and the **vet portal** show a small ring on every mare.
- **Front page.** The hero is a working foaling wheel: pick an ovulation date (or drag the slider) and the calendar ring turns, the due date and foaling-window verdict update, and the schedule Marebook would write appears underneath. Below it: what the barn manager sees, what the vet sees, the feature list, stallions, pricing.
- **Vet portal.** Rounds come first. Every row shows the mare's last exam findings. Barns are filter chips when there is more than one. The mare table is now a list that reads on a phone.
- **Easier to use in the barn.** Checkboxes are bigger with a wider tap area. Small labels are sentence case instead of spaced capitals. Dates and money use the same typeface as the rest of the text.
- **Frosted glass.** Hairlines and checkboxes are visible again in the glass theme; branded buttons keep their colour; the public pages sit on the night background with glass panels.
## v15.1 · Security hardening
- **Files are private.** Photos, videos and documents are no longer open to anyone with the link. The app opens them through links that expire after an hour. A listed stallion's photos, video and pedigree stay public with his listing.
- **Joining a barn needs the owner's approval.** Entering a barn's code now files a request. The person sees nothing until the owner approves them on the Team page (and picks their role). Home tells the owner when someone is waiting.
- **Join codes** are 10 characters instead of 6, lock out after five wrong tries an hour, and the owner can set a new one from Account.
- **Public forms** (sign-up, Contact us) accept five messages an hour from one address and refuse oversized messages.
- **Database:** helper functions moved out of the public API; record size, barn count and upload types are capped; the barn's code can't be edited directly. Re-run `supabase/schema.sql` to upgrade.
- Fixed: receipt images and links did not open for signed-in members.

## v15 · Nobody loses their preview barn
- **"Your barn is still here":** the log-in and join screens now tell anyone whose device holds horses from the preview that they're safe and will be offered to bring them in after logging in.
- **Download a backup:** one tap saves the whole preview barn to a file, before or after logging in.
- **Bring in a backup file** (Account → Setup & sample data): restores that file into a barn from any device. Photos and uploaded files only travel with the same-device bring-in.
- Bringing in is safe to repeat: records already in the barn are skipped.

## v14 · Accounts and shared storage switched on
- The site now runs on the Supabase project (`config.js`): email log-in, barns shared by join code, live sync between phones, photo and document storage, audit trail.
- **Bring in your preview barn:** after logging in, a device that still holds horses entered during the on-device preview shows a one-tap card on Home that copies them, with their tasks, costs and photos, into the signed-in barn. Sample data is skipped and nothing is removed from the device.
- Once accounts are on, the app no longer writes over the on-device preview copy.
- Database: creating a barn, joining one and changing roles are closed to callers who aren't signed in.

## v13 · Simpler screens
Every screen now does one job and nothing is shown twice. No features were removed; they moved to where you'd look for them.
- **Home:** one search box for the whole herd (mares, foals, your stallions) and one **+ Add** button, instead of four search rows. **Today** is the to-do list. **Coming up** merges heat watch, tomorrow's work and mares close to foaling. The duplicate alerts list, mini calendar, full foaling planner, foaling-watch cards and featured stallion are gone from Home; each still lives on its own page.
- **Mare profile:** split into tabs — **Overview** (gestation, heat cycle, reminders), **Breeding** (action chart, recipients, ICSI, management cards, vet sheet), **Foals**, **Costs** and **Profile** (photos, all fields, documents, notes, history).
- **Costs & profit:** split into **Summary**, **Breeding profit** and **Ledger**. Log cost, Income, Prices and Export moved to the top of the page.
- **Horses:** the roster comes first. The foaling-season planner is one line that opens when tapped.
- **Calendar:** the calendar comes first. The planner and the duplicate Today list are gone; Overdue only shows when something is overdue.
- **To-do:** empty Foals/Stallions groups are hidden, and the date controls fit on one row.
- **Account:** grouped into Barn, Membership & setup, and Marebook site. Sample-data tools are folded away.
- **Everywhere:** the public-site footer no longer appears inside the app, the preview notice is a thin strip you can dismiss, the top menu is six items (Home, To-Do, Calendar, Horses, Stallion Search, Account), and the floating Add buttons that duplicated the page buttons are gone.

## v12 · Multi-action exams
- **Log an exam → Action** is now a set of tap-to-select buttons, and you can pick several for one visit: Ultrasound, Inseminate, Culture, Deslorelin, hCG, Cytology, Uterine lavage, Oxytocin, Tease, Palpation and Flush. Type anything else in "Other". The previous text box only ever offered Ultrasound.
- Scheduled exams (14-day check and so on) can record extra actions done at the same visit.
- The action chart, last-exam read-back and vet sheet show every action.
- Follow-ups are added automatically: an ovulation check after Deslorelin (2 days) or hCG (1 day), culture results after 2 days, and a post-breeding ultrasound the day after insemination.
- When you log exams from earlier in the year, no past-due reminders are created.

## v11 · Vet portal, audit trail, documents, ICSI donors & recipients, FedEx shipping
- **Vet portal** (Vet in the top menu, and Account → Vet portal):
  - Lists every facility (barn) the vet works with and today's, 7-day or 30-day rounds grouped by facility. "Print rounds" prints the list.
  - A searchable mare directory across all facilities shows status, gestation, last exam findings, next vet item and document alerts.
  - Coggins and health papers expiring within 60 days are flagged.
  - Tapping a mare opens her record, switching barns if needed.
  - Vets join a barn with its code and pick **Join as Vet**. Vets see records, exams and documents but not costs; the database enforces this.
- **Shared info:** each mare has a **Vet sheet**, a printable one-pager with exams, vaccines, documents and what's next. **Copy summary** puts the same information in a text to send. The profile shows which vets have access.
- **Audit trail:**
  - The database records every add, change and delete with who, when, and each field's before and after. Nobody can edit it from the app.
  - Each mare has a History section, and Account → Audit log has filters and CSV export. The action chart shows who did each exam.
  - The preview keeps the log on the device.
- **Mare documents:**
  - Registration papers/birth certificate, Coggins, health certificates (CVI), vaccination records, brand inspection, DNA, breeding contracts, insurance and bill of sale.
  - Each one stores the file, its number, issue and expiry dates, the vet or lab, and a link to the digital record (eCoggins/e-CVI from GlobalVetLink or a state lab).
  - Coggins defaults to 12 months and CVIs to 30 days, with a renewal reminder 30 days before Coggins expires.
- **ICSI donor mares:** OPU sessions record follicles, oocytes, lab, stallion and embryos.
  - Entering the lab's embryo count adds that many frozen embryos to her list, with grade, stage and storage location.
  - Her profile tracks oocytes per OPU, embryo rate, frozen inventory and pregnancies, and the next OPU and lab-results reminders are scheduled.
- **Recipients tied to donors:**
  - Transferring an embryo creates or updates the recipient's profile, linked to the donor and embryo. Her pregnancy checks and foaling date are worked out from the embryo's age.
  - Pregnancy results on the recipient update the donor's embryo. The foal is recorded as the donor's, carried by the recipient.
- **FedEx shipping:**
  - The stallion page has a shipping calendar (35 days) and a list of FedEx holidays for the next 12 months.
  - FedEx doesn't pick up or deliver overnight on Sundays. Holidays block pickup and delivery; observed and reduced-service days are flagged.
  - The semen order form checks the chosen carrier (FedEx, counter-to-counter, courier), the stallion's collection days and order cutoffs. When a date won't work, it suggests the nearest one that does.
- **Foaling window** now runs through July: January–April target, April ideal, May–July late. Saved seasons still on the old June default are moved to July.
- **Database:** re-run `supabase/schema.sql` to add the audit table, vet cost privacy and join-as-vet.

## v10 · Pre-foaling vaccines, exam read-back, management cards, collection & shipping rules
- **Pre-foaling vaccines:** scheduled 30 days before each mare's due date (EWT, WNV, rabies, flu/rhino). The due date shows a "Pre-foaling vaccines" chip on her profile. Existing reminders are retitled and re-dated automatically.
- **Read the last exam back:** every exam form shows her last exam (left, right, tone, ovulation, result, notes) with follicle growth since the one before, plus earlier exams. "Read it back" speaks it aloud. While dictating, say "last exam" to hear it hands-free.
- **Mare management cards:** upload a photo, PDF or CSV of a paper breeding or vet card from her profile, or several at once with "Import mare cards" on the roster.
  - AI reads the dated entries into a review sheet: exams with ovary findings, breedings, vaccines, deworming, foaling and treatments.
  - Check each row, then import. Rows already logged that day start unchecked.
  - Imported ovulations train her heat prediction. A recent bred cycle can start her pregnancy checks.
  - Blank mare details (breed, color, registry, reg #, year foaled) fill in from the card. Cards stay on her profile.
  - Without AI, you type entries in beside the card photo. A CSV template is included.
  - AI on Netlify needs `ANTHROPIC_API_KEY` set (see `netlify/functions/read-card.mjs`).
- **Collection schedules:** stallions can collect on weekdays, odd dates, even dates, or both (for example odd dates except Sundays).
- **Cooled-semen shipping:** collections that can't ship and arrive are skipped when timing a mare's ultrasound and order. That covers Sunday deliveries, carrier holidays (New Year's, Memorial Day, July 4, Labor Day, Thanksgiving, Christmas, with observed days), Saturday when the station doesn't ship for it, and the station's own not-shipping dates.
  - The stallion calendar flags blocked dates and lists holidays ahead.
  - The order form warns when the needed date can't arrive and suggests the next one that can.

## v9 · Real accounts, phone app, heat prediction
- **Real accounts, ready to switch on:** Supabase backend (`supabase/schema.sql`).
  - Email log-in, sign-up with email confirmation, and password reset by email.
  - Shared barns with live sync across phones and team join codes.
  - Roles enforced by the database; Viewer is read-only.
  - Photo and video storage, and Stallion Search across all barns.
  - Changes save instantly on the phone, sync in batches, and wait in an outbox when offline.
- **Phone app:** installs to the home screen (manifest, icons, service worker). The app works with no signal. It shows an install prompt on Android and step-by-step instructions on iPhone.
- **Heat prediction:**
  - Predicts each open mare's next heat and ovulation from her last ovulation, learning her own cycle length. Teasing ("In heat today") updates the prediction.
  - A 35 mm or larger follicle on a recent exam flags "ovulation likely within 24–48 hrs".
  - Heat checks and follicle ultrasounds land on the calendar automatically.
  - The stallion order is lined up with his collection days so semen arrives the day before ovulation.
  - Pregnancy checks record Pregnant, Open or Twins. Open clears her pregnancy schedule and puts her back on heat watch. An ovulation logged without breeding just tracks the cycle.
  - Heat watch card on the member home.

## v8 · Foaling season & real logo
- Uses the original Marebook logo artwork in the header, footer, hero and log-in box.
- Foaling-season planner, per Charles & Kelly:
  - Target foaling window is January–April, with April as the ideal month. May–June counts as late.
  - The goal is earlier in the year, because every foal turns one on January 1.
  - The planner shows a crop timeline with every mare's due date and works the breeding dates back 340 days.
  - It shows the days left in the window and each open mare's projected foaling date if bred now.
  - It can add lights-program reminders for December 1.
- Mare cards and profiles show which part of the season the foal lands in. Foal pages show "calendar age", meaning how many months old the foal is when it's a two-year-old on paper.
- Season settings under Account let them change the window, the ideal month and the late cutoff.
- Removed the decorative orb behind the hero text.

## v7 · Brand, public site, spec pass (Oct 2026)
Built against Charles & Kelly's wireframes, page summaries, the App Build Workbook and the Platform & Ownership Checklist.

**Brand**
- New identity from the Marebook logo: night black, teal ring, silver lettering, blue orb, antique-gold accents.
- Cormorant Garamond display type, Manrope body, Pinyon Script in the logo. Light and dark themes.
- Header and footer on every page. Footer carries Hixson Group Enterprises LLC, d/b/a Marebook · Weatherford, Texas.

**Public site** (wireframe nav: mare owner · stallion owner · contact us · about us · log in / new member · herd management)
- Home page with hero, sponsored banner-ad slot, audience cards, reminder timeline, featured stallions, pricing.
- Mare owners, Stallion owners, About us and Contact us pages.
- Log-in popup with remember me and forgot password (email link or texted PIN), plus a "Not a member?" join path.
- Join page for mare owners (with membership tier) and stallion owners (ranch name, address, contact name, position, email, phone, password).
- Passwords are never stored in the preview.

**Member home** (wireframe: My Mares · Add New Mare · Foal · Stallion Search · Calendar · Daily To-Do)
- Type-ahead menus for My Mares, Foals, My Stallions and Stallion Search. Each has an Add New button.
- Stallion Search on the home page filters by breed and discipline, with results grouped by breed.
- Month calendar card, daily to-do grouped by mares, foals and stallions, today's alerts, and a featured-stallion sponsored slot.

**Profiles**
- Foal page in the wireframe layout: Date · Action column, photos plus videos, and the foal's own calendar.
- Video clips on mare, foal and stallion pages.
- Stallion page:
  - Breed shown with abbreviation (AQHA, APHA, TB…) and a discipline field.
  - Contact preference and a "Contact stallion owner" button.
  - Booking card for mare owners and a payment-portal card for owners (Stripe at launch).
- Stallion Search: breed, discipline and semen-type filters, results grouped by breed, featured listings first.

**Admin**
- Members & inquiries: every sign-up and Contact us message, CSV export and copy-all-emails.

**Preview (Netlify)**
- Opens on the public home page.
- Photos and videos are stored on the device (IndexedDB).
- Print buttons open the browser's print dialog.

## v6 · Integrations
Google/Apple Calendar (.ics), QuickBooks CSV, farm tax summary, AI receipt scanning (Claude version), voice exam entry, breeding contracts, SMS settings, team roles, offline saving.
