Zara Flutter App
Included in this replacement
Supabase initialization and authentication gate.
Google OAuth sign-in using the existing deep-link callback: io.srehub.yourzara://login-callback/
Email OTP sign-in / sign-up.
Optional profile setup (name and preferred nickname stored in Supabase Auth metadata).
Sign out / switch account.
Multiline composer: Android keyboard Enter inserts a new line; the app's send button sends.
Stop-generation notice while preserving any streamed partial answer.
Pin/unpin assistant messages, saved in local chat history.
Export local chat history as JSON to the clipboard.
Clear local chat history from Settings.
Existing glass UI, local chat history, voice input, text-to-speech, theme toggle, microphone language selection, backend health test, and AI reliability note retained.
Android launcher label is Zara.
Required configuration
lib/config.dart contains the Supabase project URL and Publishable Key. Keep those values from your existing project.
The legacy appToken is deliberately a placeholder in this replacement because the old token was present in the uploaded source. Rotate the Worker APP_TOKEN secret, then put the new matching value in lib/config.dart before building. Never put a Service Role key or Gemini/Groq provider keys in this Flutter app.
Authentication setup
Supabase Email provider must be enabled.
Supabase Google provider must be enabled and connected to the Google OAuth credentials.
Keep the Supabase redirect URL io.srehub.yourzara://login-callback/ and the matching Android intent filter already configured in .github/workflows/build.yml.
The app stores profile name/nickname in Supabase Auth user metadata.
This replacement does not create or alter database tables.
Build
Push the replacement files to the main branch or run the Build APK GitHub Actions workflow manually. Review the workflow result before installing the APK.