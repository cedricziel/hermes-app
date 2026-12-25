# Rename the app to Pocketwing and say it is independent

## Why

Nous Research raised a trademark complaint about "Hermes Agent" in the app's
title. The app needs a name of its own, and users should see inside the app that
it is not a Nous Research product.

## What Changes

- The app calls itself Pocketwing on every platform and in the store listing.
- "Hermes Agent", and "Hermes" where it means the agent or the server, stay as
  descriptions of what the app connects to.
- The About dialog and the server-setup screen show a non-affiliation notice.
- Specs that quote the app's old name in interface text are corrected in place.
  Their behaviour does not change, so they have no delta here.

## Non-goals

- No change to bundle IDs, URL schemes, storage keys, activity types, widget or
  intent identifiers, package names or protocol names.
- No new icon, and no rename of the repository.
- Text where "Hermes" could mean either the app or the agent stays as it is. The
  pull request lists it for the owner to decide.

## Impact

- Security and privacy: None. Sessions and settings stay where they are. On
  Windows the data folder is named after `ProductName` in `Runner.rc`, so that
  value stays "Hermes".
- Observability: None. The notice is static text.
