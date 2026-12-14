// Connection settings.
// Put the URL of your Supabase project and its public anon (publishable) key here
// (Supabase > Project Settings > API Keys). Never put the service_role (secret) key
// or the database password in the app: the app is public code and the database rules
// (row level security and server functions) are what protect the data.

const String supabaseUrl = 'https://YOUR-PROJECT-REF.supabase.co';
const String supabaseAnonKey = 'PASTE_YOUR_ANON_KEY_HERE';
// Set to true only after a Google Maps API key has been added to web/index.html
// and to the Android manifest; while false the app shows places as text instead of a map.
final bool googleMapsReady = false;
