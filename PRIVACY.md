# Privacy Policy for BeeCount

**Last updated**: 2026-06-25

BeeCount ("we", "our", or "the app") is committed to protecting your privacy. This Privacy Policy explains how we handle your data when you use our application.

## TL;DR (Summary)

- **BeeCount itself does NOT collect your data and does NOT operate any servers**
- **We do NOT use any analytics or tracking**
- **By default your data stays on your device; nothing is sent off-device**
- **Only when you actively enable and configure AI features, the relevant data is sent to the third-party AI provider you choose**

---

## 1. Information We Collect

**We collect ZERO user data.**

BeeCount is designed with privacy-first principles:
- No user registration required (optional cloud sync only)
- No server-side data collection
- No analytics or crash reporting services
- No advertising SDKs
- No third-party tracking

## 2. How We Store Your Data

### Local Storage
- All your accounting records are stored in a local SQLite database on your device
- Data remains on your device unless you explicitly configure cloud synchronization
- We cannot access, view, or retrieve your local data

### Cloud Storage (Optional)
If you choose to enable cloud synchronization, your data is stored in:

**Option 1: Custom Supabase Instance**
- You configure your own Supabase project
- Data is stored in YOUR Supabase account
- We do NOT have access to your Supabase credentials or data
- You control the data retention and deletion

**Option 2: WebDAV Server**
- You configure your own WebDAV server (NAS, Nextcloud, etc.)
- Data is stored on YOUR server
- We do NOT have access to your WebDAV credentials or data
- You have full control over the data

**Important**: We are NOT a cloud service provider. We do not operate any servers that store your data.

## 3. Data Sharing

BeeCount itself does not collect or sell your data, and we do not operate servers that receive it.

- By default, no data leaves your device.
- If you enable **cloud sync**, data goes only to the server YOU configure (your own Supabase / WebDAV).
- If you enable **AI features**, the data needed for your request is sent to the third-party AI provider YOU configure (see Section 10).
- We never sell your data, and we do not use it for advertising or analytics.

## 4. Permissions We Request

The app requests the following Android permissions:

### Storage Permission (WRITE_EXTERNAL_STORAGE / READ_EXTERNAL_STORAGE)
- **Purpose**: To import/export CSV files for data backup
- **Optional**: You can still use the app without granting this permission
- **Scope**: Only accesses files you explicitly select

### Internet Permission (INTERNET)
- **Purpose**: To sync data with your own cloud service (if configured)
- **Optional**: The app works fully offline without this permission
- **Scope**: Only connects to servers YOU configure (Supabase/WebDAV)

### Notification Permission (POST_NOTIFICATIONS)
- **Purpose**: To show app update download notifications
- **Optional**: Not required for core functionality

### Reminder Permission (SCHEDULE_EXACT_ALARM / USE_EXACT_ALARM)
- **Purpose**: To send accounting reminders at the time you set
- **Optional**: Only requested if you enable the reminder feature

### iOS Permissions
- **Camera**: to capture payment receipts for AI recognition (only when you use it)
- **Microphone**: for voice bookkeeping (only when you use it)
- **Photo Library**: to import/share bill data files you select

## 5. Data Security

While we don't collect your data, we implement security best practices:

- Local data is stored using SQLite with Android's built-in security
- Cloud sync uses HTTPS/TLS encryption when communicating with your servers
- Authentication credentials are stored securely using Android Keystore
- The app is open source - you can audit our code: [GitHub Repository](https://github.com/TNT-Likely/BeeCount)

## 6. Children's Privacy

The app does not knowingly collect any information from children under 13. Since we don't collect any data at all, the app can be used by anyone.

## 7. Your Rights

You have complete control over your data:

- **Access**: All your data is in plain SQLite format, you can access it anytime
- **Portability**: Export your data to CSV format
- **Deletion**: Uninstall the app or use the built-in data clearing feature
- **No Tracking**: We don't track you, so there's nothing to opt-out from

## 8. Open Source

BeeCount is fully open source under the MIT License. You can:

- Review our entire codebase: https://github.com/TNT-Likely/BeeCount
- Verify that we don't collect any data
- Build the app yourself from source
- Contribute improvements

## 9. Changes to This Policy

We may update this Privacy Policy from time to time. We will notify you of any changes by:
- Posting the new Privacy Policy in the app
- Updating the "Last updated" date
- Publishing changes on our GitHub repository

## 10. Third-Party Services

BeeCount does NOT integrate any analytics, advertising, or crash-reporting SDKs.

The following third parties are involved **only if you explicitly enable and configure the corresponding optional feature**, and each is controlled by YOU:

### AI features (optional, off by default)
When you enable AI features and configure a provider, BeeCount sends — for the request you initiate — receipt/screenshot images, voice recordings, text you type, and the category names, account names and transaction records needed to complete recognition or analysis, to the AI provider you configured:
- **Zhipu GLM** (default, `open.bigmodel.cn`, operated by Zhipu) — subject to Zhipu's privacy policy.
- **Any other third-party AI service you configure** — subject to that provider's privacy policy.

AI is OFF by default and requires your own API key. The app shows an in-app notice naming the provider and the data involved, and asks for your consent, before any data is sent. BeeCount itself neither stores nor receives this data.

### Cloud sync (optional)
- **Supabase**: subject to [Supabase Privacy Policy](https://supabase.com/privacy)
- **WebDAV**: subject to your own server's privacy policy

## 11. Contact Us

If you have any questions about this Privacy Policy, please contact us:

- **Email**: (Add your email if you want, or remove this section)
- **GitHub Issues**: https://github.com/TNT-Likely/BeeCount/issues
- **GitHub Discussions**: https://github.com/TNT-Likely/BeeCount/discussions

## 12. Consent

By using BeeCount, you consent to this Privacy Policy.

Since we don't collect any data, there's actually nothing to consent to - your privacy is protected by default! 🔒

---

## Privacy Policy (Simplified Chinese)

**BeeCount Privacy Policy**

**Last Updated**: 2026-06-25

### Brief Summary

- **BeeCount itself does not collect your data or operate any servers**
- **We do not use any analytics or tracking services**
- **By default, data is stored only on your device and is not transmitted externally**
- **Only when you actively enable and configure AI features will relevant data be sent to the third-party AI provider of your choice**

### 1. Information Collection

**We collect zero user data.**

BeeCount is designed with a privacy-first principle:
- No user registration required (cloud sync feature is optional)
- No server-side data collection
- No analytics or crash reporting services
- No advertising SDKs
- No third-party tracking

### 2. Data Storage

**Local Storage**
- All bookkeeping records are stored in a local SQLite database on your device
- Data remains on your device unless you explicitly configure cloud sync
- We cannot access, view, or retrieve your local data

**Cloud Storage (Optional)**
If you choose to enable cloud sync, your data will be stored in:

- **Custom Supabase Instance**: Stored in your own Supabase account
- **WebDAV Server**: Stored on your own server

Important: We are not a cloud service provider and do not operate any servers that store your data.

### 3. Data Sharing

BeeCount itself does not collect, sell your data, or operate any servers that receive data.

- By default, data does not leave your device.
- If you enable **Cloud Sync**, data is only sent to the server you configured yourself (your Supabase / WebDAV).
- If you enable **AI Features**, data necessary to complete the request you initiated will be sent to the third-party AI service provider you configured.

**AI Features (Optional, disabled by default)**: After enabling and configuring a provider, BeeCount sends the bill/screenshot images, voice recordings, text you input, as well as category names, account names, and relevant transaction records required to complete recognition/analysis for the request you initiated, to the service provider you configured — default "Zhipu GLM" (open.bigmodel.cn, operated by Zhipu Huazhang), or any third-party AI service provider of your choice; each is subject to its respective privacy policy. AI is disabled by default and requires your own API Key; before sending, the App will prompt you in-app naming the provider and involved data and obtain your consent. BeeCount itself neither receives nor stores this data.

### 4. Permission Requests

The application requests the following Android permissions:

- **Storage Permission**: Used for importing/exporting CSV files (optional)
- **Network Permission**: Used for syncing with your own cloud service (optional)
- **Notification Permission**: Used for displaying app update notifications (optional)
- **Reminder Permission**: Used for sending bookkeeping reminders you set (optional)

### 5. Open Source & Transparency

BeeCount is fully open source (MIT License):
- View full code: https://github.com/TNT-Likely/BeeCount
- Verify that we do not collect any data
- Build from source code yourself
- Contribute improvements

### 6. Contact Us

If you have any questions, please contact us via:
- GitHub Issues: https://github.com/TNT-Likely/BeeCount/issues
- GitHub Discussions: https://github.com/TNT-Likely/BeeCount/discussions

---

**Your privacy is our priority. 您的隐私是我们的首要任务。🐝**
