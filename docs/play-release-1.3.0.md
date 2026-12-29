# Coinly 1.3.0 (8) for Google Play

File to upload: `build/app/outputs/bundle/release/app-release.aab`

## Before uploading

1. **Done 2026-12-29.** Google Cloud > Google Auth Platform > Clients: one Android client per Play fingerprint, package `com.budget.coinly`. Without these, Google sign-in (Cloud Sync and Drive backup) fails for Play installs.
   - `90:18:30:5F:A7:99:AF:16:B1:46:61:09:BC:6F:72:54:69:88:A7:B4`
   - `D2:75:17:23:E6:08:10:BC:AF:E8:B1:C1:B0:87:B3:4F:AC:25:87:99`
   - `E0:07:4A:39:F8:71:9E:92:75:5D:2D:2A:29:38:44:B9:D7:D7:8B:F0`
2. **Done 2026-12-29.** Supabase, project `vrpgaapkanixbqurxqwu` only (check the id; Appianverse is a separate project): first check nothing but Coinly tables hang off `auth.users`, then apply `supabase/migrations/20261229120000_delete_my_account.sql`.
3. **Done 2026-12-29.** Publish the website, so https://coinlybudget.com/sync.html#delete works.

## What's new (paste into the release)

```
<en-US>
• Cloud Sync: use Coinly on your phone and at coinlybudget.com/app, with the same data on both. Optional, off until you sign in
• If both devices have data, you choose which to keep
• Loans now count in your net worth
• Clearer Home, charts and calendar
• Wider search and faster tabs
• Bug fixes
</en-US>
```

## Data safety (Policy and programs > App content)

The listing says "No data collected". That has to change with this release: Google counts data sent off the phone as collected, even when the feature is optional.

| Question | Answer |
|---|---|
| Collects or shares required user data types? | Yes |
| All data encrypted in transit? | Yes |
| Account creation | OAuth (Google sign-in) |
| Delete account URL | https://coinlybudget.com/sync.html#delete |

| Data type | Collected | Shared | Optional? | Purpose |
|---|---|---|---|---|
| Personal info: Name | Yes | No | Yes | Account management |
| Personal info: Email address | Yes | No | Yes | App functionality, Account management |
| Personal info: User IDs | Yes | No | Yes | App functionality, Account management |
| Financial info: Other financial info | Yes | No | Yes | App functionality |
| App activity: Other user-generated content (notes, categories, AI messages) | Yes | No | Yes | App functionality |

None of it is processed only in memory: choose "No" for "processed ephemerally".

Check these two yourself, because they depend on how you read Google's definitions:
- Supabase and Anthropic are treated as service providers working for you, so "Shared" is No.
- Receipt photos go only to the user's own Google Drive, when they turn on Drive backup. They are not listed above.

## After it is live

- Remove "The Android app gets Cloud Sync in its next update" from sync.html.
- Test Google sign-in on a Play install (internal testing track first). Not on the Pixel that holds real data: it runs a test-signed build, so the Play version can't install over it without uninstalling.
- Play Console asks for a trader status declaration by February 2027, or the apps are removed.
