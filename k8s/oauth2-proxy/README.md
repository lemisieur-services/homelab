# oauth2-proxy

## Pocket ID prerequisites

1. Create a confidential Pocket ID OIDC client with the redirect URI
   `https://oauth.k8s.lab.lemisieur.com/oauth2/callback`. Enable its group
   restriction and assign the groups whose members may access the protected
   applications. Without group restriction, all Pocket ID users can sign in.
   oauth2-proxy accepts unverified email claims; do not rely on the email claim
   as proof of identity in downstream applications.
2. Update the existing `oauth2proxy-oauth` item in the 1Password vault used by
   `onepassword-labk8s` with the Pocket ID client ID in `username`, client
   secret in `password`, and a **new** cookie secret in `cookie`. Generate the
   latter with `openssl rand -base64 32 | tr -- '+/' '-_'`. Do not reuse the
   GitHub cookie secret: rotating it invalidates existing GitHub sessions.
3. Ensure the store can read `sslcert-rootca` and its `root.crt` attachment.
   The certificate must validate the Pocket ID issuer at
   `https://fed.lab.lemisieur.com`. The proxy mounts it as its provider CA.

Create these prerequisites before syncing the Application. The proxy must be
able to resolve and reach the issuer for OIDC discovery. Confirm an assigned
user can sign in and an unassigned user cannot after the rollout. Client
group restrictions are checked at sign-in. Proxy sessions expire after 15
minutes, independently of Pocket ID sessions; on the next request, users return
to Pocket ID, where an active login can authorize them again without a new
sign-in. Pocket ID logout or group changes do not immediately invalidate an
existing proxy session. Restart the proxy pods after changing credentials or
the CA, since they are loaded at startup.
