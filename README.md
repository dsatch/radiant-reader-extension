# Reader

This is a framework that takes care of all the dull bits of registering, activating, reminding, logging in and editing preferences for your site visitors. 

It uses authlogic to handle sessions and provides complete interfaces both for the administrator and the visitor. The admin interface is simple and fits in with radiant. The visitor interface is more friendly (and incidentally includes a trick email field - so-called inverse captcha - that should prevent spam signups).

The visitors are referred to as 'readers' here. Readers never see the admin interface, but your site authors and admins are automatically given reader status.

## Rails 8 port

This `rails8` branch is porting the extension to Rails 8 as the `radiant_reader` gem. It starts from revision 2558b51 of jomz/radiant-reader-extension's `with_rails_lts` branch, which the Specialty Timbers NZ site runs.

Plugging extensions into Radiant on Rails 8 waits on radiant/radiant#467 (mountable engines), so the rules are ported first, as plain Ruby with tests that run copies of the old code side by side, part by part:

1. Reader accounts: validations, names, activation, who can see whom, search and postal address.
2. Groups: the group tree, slugs, visibility, membership and welcome messages.
3. Group permissions: which readers may see a page or other grouped record, including groups inherited from parent pages.
4. Messages: message functions and statuses, who a message goes to, and delivery records.
5. Radius tags: the reader, group and message tags, all kept.

All five are ported.

### Accounts (ported)

`RadiantReader::Accounts` holds the rules from the old `Reader` model. A reader is passed in as anything with the old columns, and finding, saving and signing in stay with the Rails layer.

- `combine_names`: the full name, forename and surname kept in step, as before saving.
- `preferred_name` and `preferred_informal_name`: the nickname if there is one.
- `filename`, `postal_address?` and `postal_address`, a `RadiantReader::PostalAddress` that prints as snail 0.5.7 did (copied, MIT licensed, since today's snail formats differently).
- `errors`: the save checks in the old order, as `[field, error, options]`. This includes the email already used by an admin user (`taken_by_author`) or another reader, and the old RFC 822 address pattern.
- `activated?`, `inactive?` and `activation_time`.
- `directory` (the `reader.directory_visibility` setting), `visible_to?` and `can_see?`.
- `search_conditions`: the `reader.searchable_columns` search.
- `attributes_from_user` and `user_updates`: the columns a reader shares with its admin user, both ways.
- `csv`: the directory download.

"Blank" follows Rails 2.3: only ASCII whitespace counts, so a non-breaking space is content. Password checks are ported, but hashing and sign-in wait for #467.

Two changes, decided by Dean Satchell on 16 December 2026:

- Email addresses with non-ASCII characters, such as `kiri@whānau.nz`, are accepted when they're valid UTF-8 and otherwise fit the old pattern. The old pattern raised an error on them. ASCII addresses are judged as before.
- vCards are dropped. The old code called `Vpim::Vcard::Maker`, which the vcard gem the site runs (0.2.16) doesn't define, so vCard downloads failed. The Rails layer leaves out the `.vcf` formats and links.

The tests run the old model in a separate Ruby with ActiveRecord stubbed, against a copy of snail 0.5.7 in `test/legacy/snail`.

### Groups (ported)

`RadiantReader::Groups` holds the rules from the old `Group` and `Membership` models and the ancestry gem (1.2.4) that kept the group tree. A group is passed in as anything with the old columns.

- `slug` and `slugify`: a new group without a slug gets one from its name.
- `errors`: the save checks in the old order. These cover the ancestry format, a group under itself, a missing name or slug, and a name or slug already used.
- The tree, in ancestry's format (the ids from the top down, joined by `/`): `ancestor_ids`, `parent_id`, `root_id`, `root?`, `depth`, `child_ancestry`, `ancestry_under`, `child?`, `descendant?` and `moved_ancestry` for the groups below one that moves.
- `arrange`: the nested tree the admin pages and menus showed. `by_position` sorts children as the views did, and `options_from_tree` gives the indented group menus.
- `directory` and `visible?`: the `reader.directory_visibility` setting for groups.
- `filename`, `welcome` and `distinct`.

Kept as they were:

- **Ordering:** the tree is ordered by ancestry, not position. The views sorted each group's children by position, but not the top-level groups. The group menus weren't sorted at all.
- **Deleting a group:** this deletes every group below it, but leaves their memberships. Remove opens a page that says what goes with the group, and lists the published pages only it keeps private. Those pages, and any below them that were private because of them, are unpublished, unless the `reader.unpublish_private_pages?` setting ("Unpublish private pages if the only group is deleted") is off. It's on to begin with, and applies however a group is deleted.
- **Admitting a reader twice:** this makes a second membership. Lists still show each reader once.

Two changes:

- **Slugs:** these come from today's stringex (2.8.6) instead of 1.3.3, as Dean decided on 16 December 2026. The two agree on ordinary names, and existing slugs are kept. They differ on dotted names, money and rare symbols. Like Radiant before it, stringex adds its methods to `String`; `stringex_lite` is loaded, which leaves out its ActiveRecord hooks.
- **A group with no name:** this used to raise an error when its slug was made. Now the save checks report it.

The tests run the old model with ActiveRecord stubbed, against a copy of ancestry 1.2.4 in `test/legacy/ancestry`.

### Group permissions (ported)

`RadiantReader::Permissions` holds the rules from the old `GroupedModel` and `GroupedPage` modules, the `Permission` model and the site controller's page check. A permission ties a group to a page, message or other record, and is passed in as anything with `group_id`, `permitted_type` and `permitted_id`.

- `group_ids`: a record's groups, read by its base class (`Page` for every page type).
- `visible?`: whether a reader may see a record, where admins see everything. `listed?` gives the lists, where being an admin doesn't count.
- The page checks, by a page's groups with those of every page above it: `page_visible?`, `page_listed?`, `page_restricted?`, `page_reader_visible?`, `page_cache?` and `page_access`, the public site's check, giving `:ok`, `:login_required`, `:activation_required` or `:access_denied`.
- Smaller helpers: `restricted?`, `reader_visible?`, `cache?` (restricted pages aren't cached), `single_group_id`, `permitted_readers`, `permit`, `group_id_list` and `parse_group_id_list`.
- `page_group_ids` and `inherited_group_ids`: a page's groups, with those of the pages above it.
- `attached_group_ids`, `inherited_groups`, `inherited_group?`, `group_inherited?` and `permission_for`: the admin permissions screen and its toggle.

One change, decided by Dean Satchell on 16 December 2026:

- **Pages inherit their ancestors' groups.** A page below a members-only page is members-only too. A reader must be in one of the groups at each level that has groups, the page's own and each page's above it, so a Council page below a members-only page is for Council members who are also members; admins see everything. The page a refused reader sees names the groups they'd need to join. The old site went by a page's own groups alone. The tests check the page rules against the old checks run on each page's inherited groups, with each level also required.

Kept as it was:

- **The admin screen and its toggle look up permissions by the page's own class name.** Permissions are stored as `Page`. So for a page of another type, such as an `ArchivePage`, the screen misses inherited groups. The toggle also makes a permission that the page's own groups never see.

The tests run the old modules with ActiveRecord stubbed.

On the site (`RadiantReader::GroupedPage`, included in Radiant's `Page`, and `SiteControllerExtensions`, prepended to `SiteController`): before Radiant shows a page with groups, or below a page with groups, a visitor is sent to sign in, a reader who hasn't activated to activate, and a reader in none of the groups gets the access denied page in the reader's layout. Such pages aren't cached. The access denied page names the page's groups that the reader may see by the `reader.directory_visibility` setting, its own and those above it, with a link to join each public one (Dean, 19 Dec 2026). Its `account.not_allowed` region lets another extension add to it, such as a way to subscribe: `Radiant::AdminUI.instance.account.not_allowed.access << "my_partial"`, which can read `@groups_with_access`. A group's pages are `group.pages`, and a page's groups `page.groups`; `page.group_chain` gives each page's own groups up to the top.

### Messages (ported)

`RadiantReader::Messages` holds the rules from the old `Message`, `MessageFunction` and `MessageReader` models, the notifier and the admin message page's send action. Messages and deliveries are passed in as anything with the old columns.

- Functions: `FUNCTIONS` (welcome, invitation, group welcome, group invitation, password reset and activation), `function`, `add_function`, `humanize_function` and `function_description_key`.
- Statuses: `STATUSES`, `status_name` and `published?`. `administrative?`, `administrative_listed?`, `ordinary_listed?` and `published_listed?` give the lists, where Hidden counts as published.
- `errors`: a message needs a subject and a body.
- `functional`: the message to send for a function, for the whole site or a group.
- Who a message goes to: `possible_readers`, `delivered_reader_ids`, `delivered_to?`, `delivery_to` and `recipients`, for the page's options: everyone, those not yet sent it, inactive readers and selected groups.
- Sending: `deliver` gives the readers whose send failed; `outcome` gives the page's notice, the new status and the groups to record.
- `email`: the message email's sender, Reply-To, subject, layout and host, from the settings or the admin who wrote it.

"Selected groups who are subscribed to newsletter" isn't here: NZFFA added it to its fork with group 211 in the code, and the membership manager ports it with its `membership.newsletter_group_id` setting.

Five fixes, decided by Dean Satchell on 16 December 2026:

- **Sent messages are marked Published.** The old send meant to, but assigned a local variable, so a group's message list and the `r:group:messages` tags never showed a sent message.
- **Deliveries count up to now.** The old list of who a message was sent to stopped at the time the server last started, so sending to those not yet sent it went again to everyone sent since then.
- **Every send is recorded.** Sending to everyone, inactive readers or those not yet sent it failed after the emails went out, because the page read the selected groups, so the send wasn't recorded. Those are now recorded with no groups.
- **A group without its own message uses the site's.** For a function such as a group invitation, the old code failed when the group had no message of its own, though its comment said it fell back.
- **The subject prefix and Reply-To are set.** The subject starts with the `email.prefix` setting, which is blank by default, and replies go to the sender address. The old notifier meant to set both but didn't.

Kept as it was:

- **Sending to no one says all deliveries failed.**
- **Function names are compared exactly,** where the old database query could ignore case. The admin form only stores the standard names.

The tests run the old models, notifier and send action with ActiveRecord and ActionMailer stubbed, and Radiant's `Status` (MIT), copied into `test/legacy/radiant`.

### Radius tags (ported)

Every tag is described under Available Tags in Radiant's page editor. The help is in `lib/radiant_reader/tag_help.rb`: the old modules' descriptions, corrected where they no longer matched the tags, with the missing ones added.

`RadiantReader::Tags` holds every tag from the old `ReaderTags`, `GroupTags` and `MessageTags` modules, 82 in all, with their attributes, plus the two old names that render their replacements (`r:truncate` and `r:recipient:edit_url`). `Tags.define_on` adds them to a Radius context. What they need from Rails, such as the reader signed in, finding readers and groups, the routes and the translations, comes from `tag.globals.reader_env`, a `TagEnvironment` the engine sets for each page; the module's comment lists what it answers. On a site page it takes them from the page's request: the reader signed in (as the reader's controllers find them), the site's address for links, and the page number for paginated reader lists. An email has no request, so nobody is signed in and links use the host they're given. (Until 20 December 2026 only the email side existed, so on the site nobody was signed in for the tags, `r:readers:each` failed and `r:reader_welcome` stopped the page; found by trying the pages in a browser.)

- Readers: `r:reader` and its fields, organisation and postal address, `r:if_reader`, `r:unless_reader`, `r:readers:each`, `r:reader_list`, `r:reader_welcome` and `r:reader:controls`.
- Page access: `r:reader_access` and its `r:groups:each`.
- Groups: `r:group` and its fields, home page, messages and subgroups.
- Email messages: `r:site`, `r:recipient` and `r:sender` and their fields and links.
- Messages on pages: `r:message` and its subject, body, address and link.
- `r:truncated`, `r:reader_css` and `r:reader_js`.
- `r:absolutize_relative_links`, from NZFFA's own extension: it gives the links and images inside it the address in the `site.host` setting. Put it around content an email shares with the website, such as a newsletter, since a link like `/news` goes nowhere from an email.

With the [CKEditor extension](https://github.com/dsatch/radiant-ck_editor_filter-extension), the page editor's **Add from the site** forms choose from the site's groups, which this gives them.

Six fixes, decided by Dean Satchell, all but the last on 17 December 2026:

- **What readers type is escaped.** Their names, email, description, address, phone and other fields, in the reader and recipient tags and the welcome greeting, show exactly as typed. Text that admins write, such as group names and message subjects, is unchanged.
- **`r:reader_access` lists inherited groups**, the page's own and then those of the pages above it, each once, as pages now inherit them.
- **`r:sender:name` and `r:sender:address` show the sender.** They looked their values up under the wrong names, so they were always blank.
- **`r:readers:each group="..."` lists that group's readers,** by its id or name. Before, it always showed an error.
- **`r:truncated` with no `words`, `chars` or `length` keeps 30 words,** the reader helper's own default. Before, it showed all the text with "…" added.
- **`r:truncated` keeps a space between paragraphs,** list items and lines (2 January 2027). Before, removing the tags ran the last word of one into the first of the next.

Two more changes, which need no decision:

- **The looping tags join their results.** `r:readers:each`, `r:group:messages:each` and `r:reader_access`'s `r:groups:each` returned their list as it was, which Ruby 1.9 and later print in brackets and quotes, such as `["<li>Ann</li>", "<li>Bo</li>"]`. Radiant's own looping tags join theirs.
- **`r:readers:each` checks its `by` and `order` attributes**, as `r:group:subgroups:each` does, instead of putting them straight into the database query. A wrong value still shows an error.

Kept as it was, as decided:

- **New readers' passwords are kept in plain text until they first log in,** so welcome emails can show them with `r:recipient:password`.
- **`r:reader:postal_address` leaves an empty line for a missing first line, city, postcode or country.** It skips a missing second line or province.

The tests render about 80 templates with Radius through the old modules and the port, with the same readers, groups, messages and pages (`test/support/tag_fixtures.rb`), and compare the results. The old modules run with ActiveRecord, ActionView and the routes stubbed, on a stand-in for Radiant's page context; `truncate` and `pagination_find_options` are copied there from Rails 2.3.18 and Radiant 1.1.4, both MIT licensed.

### Rails layer (started)

The Rails layer didn't wait for #467. It builds on [Radiant's `rails8` branch](https://github.com/radiant/radiant/tree/rails8), under `RadiantReader`, so a later namespacing change is mostly renames. So far:

- **The engine and tables.** One migration creates the reader's tables on a new site and leaves an existing site's alone.
- **Models.** Groups, memberships and permissions; the Reader, whose passwords use bcrypt, with old authlogic hashes checked and replaced at the next sign-in; and messages, sent as Radiant pages in the message's layout, with the reader's tags on Radiant's pages.
- **Signing in, activation and password reset**, at the old addresses (`/account/login`, `/account/activate/:id/:code`, `/account/repassword/:id/:code` and the rest), with every old route named as before. The pages render in the Radiant layout the `reader.layout` setting names, through the [radiant_layouts](https://github.com/dsatch/radiant-share-layouts-extension) gem, with the old Haml views rewritten in ERB, as Radiant's are.

Signing in no longer uses authlogic. `RadiantReader::ReaderSession` follows authlogic 2.1's rules for readers, and a test runs authlogic 2.1.11's own session modules (copied into `test/legacy/authlogic`, MIT licensed) side by side with it:

- by nickname or email address and password, with errors on the field, worded by the locale file;
- 50 failures in a row lock the reader out for two hours from the last attempt;
- a sign-in counts the login, keeps the last and current sign-in times and addresses, and renews the activation and password reset links' token;
- the reader is remembered in the session and in a cookie, for three months with "remember me";
- HTTP basic authentication works, and so does a feed's single access token, for that request;
- every request records `last_request_at`, now without renewing the token in the reader's emailed links (authlogic saved the reader to record it, so a reset link stopped working if the reader went on browsing while signed in; Dean, 19 December 2026);
- an admin user signed in to Radiant is signed in as their reader, and signing out signs them out of Radiant too.

Four changes from the old behaviour, decided by Dean on 19 December 2026:

- **A failed sign-in says so.** A wrong password and an unknown nickname or email get the same message, "we don't recognise that combination", with the forgotten-password link. Missing details and the lockout show their own messages. Both fields are highlighted for either, for the same reason. The old form highlighted only the field at fault and showed no text.
- **The signed-out greeting shows.** Both the account controls and `r:reader_welcome` asked for a translation that didn't exist. They now use the existing "Welcome! To take part, please log in or register.", and "please log in." alone when registration is off (where the tag used to show nothing).
- **An admin's reader is signed in once**, when no reader or a different one is signed in. The old code signed them in again on every request, counting a login each time.
- **The cookie is hidden from page scripts** (httponly), sent only over HTTPS when the site is served over HTTPS, and not sent with other sites' requests (SameSite=Lax).

Each page is also rendered twice in the tests, with the new views and with copies of the old Haml views, and the two compared. Two changes Rails 8 makes for us: the inline sign-in and account controls answer JavaScript requests only from the site's own scripts, and Gravatars are gone: readers upload their own photos instead, optional, with their initials when there's none and admins able to remove one (Dean, 19 December 2026); see below.

**Signing in with an emailed code** (Dean, 30 December 2026). The sign-in page also offers to email a six-digit code, for people who don't remember their password. Passwords work as before.

- A code works once, for 15 minutes, in the browser that asked for it, and five wrong tries end it. It signs in somebody locked out by wrong passwords, and confirms the address of somebody who hasn't yet. It never signs anybody in to Radiant's admin.
- An address can ask for 5 codes an hour, and an internet address for 20. These are counted in the `reader_email_requests` table, which holds only digests of the addresses and codes, for an hour. As with registration, a site behind a proxy with a public address must list it in `config.action_dispatch.trusted_proxies`.
- The page says the same whether or not the address has an account, and so does the forgotten-password page, which has the same limits. The emails are sent by a background job (`EmailRequestJob`), so the time taken doesn't say either. Rails' own async queue will do.
- The email's words are in the locale files (`reader_extension.sign_in_code_email`), not a message in Readers → Messages, since one edited to lose the code would leave people unable to sign in. It uses the `email.layout` setting. Its subject names the site (`site.name`, or else `email.name`).
- `reader.sign_in_codes?` turns it off. It's on to begin with.

**A password set from an emailed link is the reader's only.** An admin user's password for Radiant stays as it was. Changing it at `/account/preferences` changes both, as before, if the current password given is also the one for Radiant; changing it in Radiant always changes both.

Passwords and codes are kept out of the logs.

**One form each** (Dean, 26 December 2026), so that the membership manager can add to these pages rather than have its own:

- **Registration** is at `/account/register`, and its other address, `/directory/readers/new`, goes there. It asks for a name, email address and password. An address that's already registered gets links to sign in and to reset the password. Another extension can add the phones and address to it (`edit_phone`, `edit_mobile` and `edit_address` in the `account.new` form region), and change what registering does by overriding the methods marked for that in `AccountsController`. Its spam trap is hidden without the site's styles. A form sent within 3 seconds has to be sent again, and only 20 accounts can be made from one internet address in an hour (the settings `reader.registration_seconds` and `reader.registrations_per_hour`; blank or 0 turns one off). Someone who registers other people isn't limited. The count is in Rails' cache, so a site with several servers needs a cache they share, and a site behind a proxy with a public address must list it in `config.action_dispatch.trusted_proxies`, or all its visitors count as one.
- **The account page**, `/account`, shows the reader's contact details, groups and messages, with links to the two forms. New readers go straight to it: it asks them to confirm their email address, with a link to send the message again, until they have. Without a directory (`reader.directory_visibility` is none) a reader's own profile page goes to it.
- **Contact details** are at `/account/edit_profile`: the name, phones, address and photo, and whatever the settings switch on. Whether to share them is asked only where there's a directory.
- **Sign-in details**, the email address and password, are at `/account/preferences`.
- **Three settings**: `reader.registration_words` ("Registration page words") is shown above the registration form, as HTML or plain paragraphs, `reader.show_nicknames?` asks for a nickname, off unless switched on, and `reader.default_country` is the country a new address starts with, which was always USA. A reader's own country is kept even if it isn't in the list.

**The rest of the account pages** followed: registration (with its hidden email field and spam trap), the dashboard, the account settings and profile forms, the directory, a reader's own and other readers' pages, groups and their members (with CSV downloads), and the messages sent to a reader. Their parts are still Radiant admin UI regions, so a site or another gem can add to them, as `Radiant::AdminUI.instance.account.edit.add(:form, "my_fields")`. Changes Dean decided on 19 December 2026:

- **The forms take only their own fields.** They take the account fields and those the settings switch on; another gem adds its own with `RadiantReader::Accounts.add_form_fields`.
- **Changing the email address or password needs the current password.**
- **Subscription boxes change only the public groups they show**, as on the membership manager's forms; the old form replaced all the reader's groups with the ones ticked.
- **The private and grouped directories work.** They called `@groups.any`, which doesn't exist, so they always failed.
- **Readers' own photos where the Gravatars were**, with their initials when they have none; see below.

Also changed: vCard links are gone with vCards (decided 15 December); what readers typed is escaped, as in the tags; a reader's description keeps Textile and the old GENEROUS tags through today's sanitize gem; and readers' email addresses are hidden from harvesters as Rails 2's `mail_to encode: :hex` did, ported and checked against actionpack 2.3.18's own (copied into `test/legacy/actionpack`, MIT licensed). The profile form's countries are snail 0.5.7's list.

Kept as before, though worth knowing: the directory lists only readers whose `disabled` column is false, and the column has had no default since it was added in 2015, so readers no admin has saved since then aren't listed; the directory's caching checks a setting nothing sets, so it's never cached; saving the profile form with an error shows the account form; a new password is kept in `clear_password` until the reader next signs in; and the messages list (`/directory/messages`) has no page, as before.

**Readers' photos.** The profile form has an optional photo field, after the names: a JPEG, PNG or WebP photo up to 5 MB. The type is read from the file itself, not its name. An upload is turned the right way up, cut down to 1024 pixels on its longer side and saved without its metadata (EXIF, which can say where and when a photo was taken), so the file as uploaded isn't kept; one that opens into more than 40 million pixels is refused before it's resized. Pages show square thumbnails at 18, 40 and 128 pixels, made the first time each is shown, at twice those sizes so they're sharp on high-density screens. A reader can replace or remove their photo; admins remove one with `Reader#remove_photo!`, and get a button for it with the admin pages. A refused photo shows the profile form again with the reason.

Photos are stored with Active Storage, which Radiant loads; the site's `config/storage.yml` says where files go. Resizing needs **libvips** on the server: `brew install vips` on a Mac, `apt install libvips42` (or `libvips42t64`) on Debian and Ubuntu. CI installs it.

Also fixed in this round: the models' labels and validation messages in the locale files were under the old model names (`reader`, `group`), which the namespaced models don't look up, so pages showed Rails' generic text, such as "this does not match the expected format" for "this doesn't look like an email address", and lost every Dutch label. They're under `radiant_reader/reader` and the like now. A site that overrides them in its own locale files needs the new names too.

The readers admin pages, group permissions on pages, the groups admin pages, the messages admin pages, group invitations, the settings page and the page screens' groups are done.

**Available Tags.** The message form has the link the page editor has, to a list of every Radius tag with its help. Other extensions' tags are in it, and the tags that work only in messages come first: those whose help starts "Only for use in emails". It replaces a short list in the old extension that its pages never showed.

The groups admin pages (the tree, new, edit, a group's page with its membership and page ticks, and putting subgroups in order) are as before, with three changes Dean decided (19 Dec 2026):

- Every one needs an admin.
- The ticks send a form, checked with Radiant's token, rather than a link that changed data. With Turbo they redraw in place, as the Prototype script did; without it the group's page reloads. A member's role is edited in place in a Turbo frame.
- The remove page, which had no route and used a partial that didn't exist, isn't ported. The Remove link asks, then deletes, as before.

The messages admin pages (the list, new, edit, delete, and a message's page, where it's previewed and sent to everyone, those not yet sent it, inactive readers or chosen groups) and group invitations (paste a list of people, check it, then readers already here join the group and get its welcome, and new ones are made and get its invitation) are as before, with these changes Dean decided (19 Dec 2026):

- Sending a message is a form, checked with Radiant's token.
- The preview's frame shows the email as a reader would get it. The old frame's template was empty, so it was always blank. Sent times read 12:05:30, not 12:05"30.
- A message's groups are still ticked in the Open/Restricted popup, now opened with Radiant's own popup controller. The ticks are part of the form and save with it, where a Prototype script copied them into a hidden list.
- Invitations need an admin, as every reader admin page does. Their notice gives the counts once ("1 existing and 2 new readers invited"), where it repeated itself for each new reader. A new reader that can't be saved, such as one whose email is already taken, is skipped and named in a second notice, where the page crashed after the rows before it had been saved and emailed. A list that can't be read, such as one with a stray quote mark, is shown again with the reason. The check page shows an existing reader's organisation in its own column, not their phone. New readers take only the check page's fields. The list to check shows in a browser, which Turbo prevented. Checking a list saves nothing: readers already here keep their passwords (2 Jan 2027).

The Function menu says when a message is sent (Dean, 2 Jan 2027):

- A line under it says when the site sends a message with the chosen function, or, with none, that it's sent by hand.
- The invitation isn't offered, except to a message that has it: nothing sends one, here or in the old extension. `send_invitation_message` is still there for another extension to call. The settings page lists it only when there is one.
- A group's welcome needs a group, since it's sent only when it's the group's own. The form asks for one, and the group's page no longer shows a welcome with no group as its own.
- An invitation with no group is for every group that has none of its own, and the page for inviting people uses it. It asked for the group's own, though sending already fell back to this one. In the email, `r:group` is the group it's sent for.
- With no "Registration complete" message, confirming an address sends none. It showed an error page, once the address was confirmed.
- The groups named on a message's page are links again; they showed as their HTML.

Two old quirks are kept: the mail-merge help on the message form is ported but, as before, isn't shown, because the message regions have no place for it; and a group's welcome goes only to readers who have activated their accounts. The sender's address in the preview's headers now shows, as ERB escapes it: Haml 3 didn't, so the browser read `<office@example.nz>` as a tag. NZFFA's "selected groups who are subscribed to newsletter" option, with group 211 in the code, isn't here: another extension adds delivery options with `RadiantReader::Admin::MessagesController.add_delivery_option`, as the membership manager does with its newsletter group setting. An added option is shown before "Selected groups...", or after it with `after_selected_groups: true`; with `none_found:` (a translation key), an option that finds no one shows that notice instead of "All deliveries failed". The membership manager uses both, so its options sit and answer as NZFFA's page had them.

The settings page (Settings > Readers) shows and edits the reader's settings and lists the messages sent for each purpose, as before, for admins only. The settings are defined as before, with the same defaults, such as `reader.directory_visibility` = private. Radiant 1 stored each default whenever the site started; Radiant 8 doesn't, so, as Dean decided (19 Dec 2026), a migration stores each default a site doesn't have yet, leaving any it has alone, even a blank one. Run `rails db:migrate` after installing. Radiant 8 doesn't yet refuse a value its definition doesn't allow, such as a directory visibility outside the menu's choices: its setting validation was a method Rails 2 ran by itself and later versions don't.

Radiant's page screens show a page's groups as before: the page tree has an Access column (Open, or Restricted with the groups named when you point at it), and the page form has an Access link that opens the groups popup, the same one messages use, whose ticks save with the page. A page rendered from a Rails view (the layouts gem's `RailsPage`) is never cached, as before.

- **A page restricted by the pages above it shows as Restricted** in the page tree and on the page form, which stays Restricted with no groups ticked; pointing at it names the groups from the pages above, a reader needing one group from each restricted level (Dean, 21 Dec 2026). The old screens went by a page's own groups, so such a page showed as Open, though the site restricts it.

Subgroups are dragged into order with the browser's own drag and drop rather than script.aculo.us. The old page's script that made the pages and people boxes the same height isn't kept. The reader's admin pages refuse a form sent without Radiant's token before anything else runs, since Radiant's own check comes after its sign-in check and lets such a request through. The old extension stays in `legacy/` until the port is done, as the source the tests compare against.

Run the tests with `bundle install` and `bundle exec rake`. They use a temporary SQLite database. To run them on MySQL, make an empty database each time and name it in `TEST_DATABASE_URL`, such as `trilogy://root@127.0.0.1/reader_test`.

## Status

Compatible with radiant 1, which is nearly out. You can use radiant edge to try this out. Expect a few point releases as radiant 1 is finalised.

Multi-site compatibility is currently missing but will follow as soon as I can add a better scoping engine to radiant core.

## Note on internationalisation and customisation

The locale strings here are generally defined in a functional rather than grammatical way. That is, they have labels like `activation_required_explanation` rather than being assembled out of lexical units. This is partly for flexibility of translation, but also because it gives you an easy way to change the text on functional pages like reader-preferences and registration forms.

### Languages

The reader brings its own words in English and Dutch (`config/locales`). On Rails 8, Radiant shows English where a language lacks a word, and Rails' own words (month names, date order, validation messages) come from the rails-i18n gem (radiant/radiant#486), so the reader no longer carries Dutch month names of its own. Pages use the site's default language, the one on Radiant's settings page, as before; readers don't choose one.

The reader's locale files don't name a language (`this_file_language`), so they don't make Radiant offer one. Radiant's own admin words in another language come from its language packs, such as the Dutch one; a site whose admin pages should be in Dutch installs that too.

## Requirements

Versions 3.x of reader are designed to work with radiant 1 and will not work with older versions. There's a '0.9.1' tag in the repository for the last release that will.

Since you now have to install reader as a gem, all of its gem-based dependencies will be taken care of for you, but you may need some system libraries. We use Sanitize to whitelist html input. Sanitize uses Nogogiri to parse html, and Nokogiri needs `libxml2` and `libxslt` to do that. If you've installed imagemagick to work with radiant assets, it's very likely that you have those libraries already. If not, you will need to install them before you can install the reader gem.

## Installation

Install the gem:

	sudo gem install radiant-reader-extension

add it to your application's Gemfile:

	gem 'authlogic', "~> 2.1.6"
	gem radiant-reader-extension, '~>3.1.0'

and then you can bring over assets and create data tables:

	rake radiant:extensions:reader:update
	rake radiant:extensions:reader:migrate

## Configuration

All the main configuration settings can now be managed through the `settings > readers` configuration pane. They have sensible defaults but you will need to choose a layout for reader-administration views and supply the name and email address that messages should appear to come from.

## Readers

This is primarily a framework and its main purpose is to take care of the dull minutiae of account-management. The basic reader framework provides for:

* registration with honeypot spam trap
* activation by email confirmation
* logging in and out
* password reminders
* signing in with an emailed code instead of a password
* change the email address or password
* update contact details and photo
* an account page on login
* configurable members directory with csv and vcard export
* administrative email messages for welcome, invitation, etc
* ad-hoc email messages to some or all readers
* group-membership
* group-based access control
* group-based messaging
* configurable directory service

## Reader groups

The extension also includes a group-based access control mechanism. You can organise your readers into groups (either by invitation or by public subscription) and any resource (eg a page) associated with one or more groups is visible only to their members. Anyone else attempting to access the page will be prompted to log in (or register, if registration is permitted).

You can use the group mechanism in a simple way just to create self-selected interest groups, or you can disable public registration and use the full group-hierarchical functionality to provide a very secure system of controlled access to selected resources. 

The group-scoping mechanism is easily extended to other classes:

	class Widget < ActiveRecord::Base
	  has_groups
	  ...
	end

So the forum extension, for example, includes the ability to make a forum visible only to members of selected groups.

For more reader-facing usefulness please see our [forum extension](http://github.com/spanner/radiant-forum-extension) for discussions and page/blog comments and [downloads extension](http://github.com/spanner/radiant-downloads-extension) for secure access-controlled file downloads. We also have extensions for public submission of calendar events and assets, which will emerge here soon.

## Layouts

We use the `layouts` extension to wrap the appearance of your public site around the views produced by the reader extension. You can select a layout with the dropdown list on the reader configuration page.

The laying-out is achieved by defining lots of fake page parts in the reader views. All your layout has to do is include those page parts with the usual `<r:content />` calls.

* `<r:content />` on its own will hold the main page content: login form, activation form, dashboard or whatever.
* `<r:title />` is always the page title
* `<r:content part="introduction" />` will provide a separate opening paragraph for layouts that require it
* `<r:content part="sidebar" />` will (sometimes) provide relevant marginal content
* `<r:content part="breadhead" />` is a more minimal breadcrumb trail that omits the present page and is suitable for use above the page title
* `<r:content part="controls" />` will show a standard 'hello [name]' block with login and logout and so on, but only on an uncached page. If the page is cached it will render an empty div with class 'remote_controls' that you can populate with javascipt. An ajax call to `/reader_session/show` will return the same controls block.
* `<r:content part="signals" />` will render any confirmation or error flashes. Not suitable for cached pages.
* `<r:content part="person" />` rendered a gravatar and link for the current reader; in the Rails 8 port it's empty until readers can upload photos

You don't really need anything but the main title and content tags:

	<h1><r:title /></h1>
	<r:content />

will do just fine to start with.

## CSS and Javascript

Some standard formatting and interaction is included for you to build upon.

The gem's `reader.js` (in `app/assets/javascripts`, served by Radiant's asset server and linked by `r:reader_js`) fetches remote content (`a.remotecontent`, such as the control block mentioned above), gives flashes and errors a link that fades them out, and makes `a.toggle` links show and hide what their `rel` selects. The old one needed jQuery, which Radiant no longer brings, so this one is plain JavaScript; the old file's jQuery colour animations and `$.fn.blush`, which nothing used, aren't kept.

The gem's `reader.css` (in `app/assets/stylesheets`, linked by `r:reader_css`) is the default formatting of reader-facing forms and lists, converted by hand from the old `reader.sass`. It hides the registration form's spam trap, so link it or copy that rule. I recommend that you override it selectively rather than replacing it completely: link it with `r:reader_css` and then bring in your own stylesheets afterwards.

Both used to be copied into the site's `public` folder, at `/stylesheets/reader.css` and `/javascripts/reader.js`; the tags now link the gem's files at the addresses the asset server gives them. A layout that linked the old addresses directly should use the tags instead.

Or you can replace the whole lot with your own recipe, of course.

## ReaderPages

You can also provide a more customised directory service by creating a ReaderPage and populating it with the many `r:readers` and `r:reader` tags that are defined here.

## Directory Visibility

There are four levels of directory visibility, and the behaviour of your site is set by the `reader.directory_visibility` configuration entry:

* *none* is the default. No reader details are shown to anybody.
* *public* means that anyone can see the directory. Individual readers can still opt out, but this is intended for public directory services with the expectation that people want to be shown.
* *private* means that only logged in readers can see the directory. Useful for closed groups and works well as an internal directory for an organisation or team.
* *grouped* means that only logged in people can see the directory and that they can only see those people with whom they share a group. Useful for more complex authorization requirements but also for sites that have a privileged core group and unprivileged guests.

## Using readers in other extensions

All the reader pages (both public and administrative) are sharded in the AdminUI. The public-facing administration and directory pages are all in `admin.accounts`, since the admin-facing views are already in `admin.readers`.

Most of your reader-facing controllers will want to inherit from `ReaderActionController`.

Marking a reader as untrusted does nothing here apart from making them go red, but in the forum it prevents participation and we assume that in other extensions it will have a similar limiting effect.

## Bugs and comments

[Github issues](http://github.com/spanner/radiant-reader-extension/issues), please, or for little things an email or github message is fine.

## Acknowledgements

William Ross of spanner ltd wrote the original. Benny Degezelle, Craig Ambrose and Andrew Bloomgarden worked on it after that. Rails 8 version by Dean Satchell.

It includes parts of snail by Lance Ivy, Rails by David Heinemeier Hansson, and a sanitize configuration by Ryan Grove, all MIT licensed.

## Licence

MIT. See [LICENSE](LICENSE). The original is copyright spanner ltd 2007-11, released under the same terms as Rails and Radiant. One file kept for the tests, `legacy/lib/rfc822.rb`, is by Cal Henderson and Tim Fletcher under [CC BY-SA 2.5](https://creativecommons.org/licenses/by-sa/2.5/); it isn't part of the gem.
