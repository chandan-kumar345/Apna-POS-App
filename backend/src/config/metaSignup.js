// These public identifiers and server secret resolution are used by Embedded Signup.
module.exports = {
  get appId() { return process.env.META_APP_ID || '3643190475832679'; },
  get appSecret() { return process.env.META_APP_SECRET || process.env.WHATSAPP_APP_SECRET || ''; },
  get configId() { return process.env.META_EMBEDDED_SIGNUP_CONFIG_ID || '1659729462561672'; },
  get publicBaseUrl() {
    return (
      process.env.META_PUBLIC_BASE_URL ||
      process.env.RENDER_EXTERNAL_URL ||
      (process.env.RENDER_EXTERNAL_HOSTNAME
        ? `https://${process.env.RENDER_EXTERNAL_HOSTNAME}`
        : undefined)
    );
  },
};
