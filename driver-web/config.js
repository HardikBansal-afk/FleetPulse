// FleetPulse Driver website settings. Use the same Supabase project as the owner app.
// The publishable key is meant to be public (Row Level Security protects the data).
// Never put the secret / service_role key here.
window.FLEETPULSE_CONFIG = {
  projectURL: "https://YOUR-PROJECT-REF.supabase.co",
  publishableKey: "YOUR-PUBLISHABLE-KEY",
  // Custom link scheme of the FleetPulse Driver iPhone app, used by "Open in the iPhone app".
  iosAppScheme: "fleetpulsedriver"
};
