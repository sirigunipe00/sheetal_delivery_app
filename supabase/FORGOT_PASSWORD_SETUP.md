# Forgot password setup (Sheetal Delivery Partner)

## 1) Supabase Dashboard

**Authentication → URL Configuration → Redirect URLs** — add:

```
sheetalpartner://login-callback
```

Keep the customer app redirect (`sheetal://login-callback`) as well.

## 2) App (wired in code)

- Deep link: `sheetalpartner://login-callback` (Android + iOS)
- Sign in → **Forgot password?** → email → reset link
- Opening the link on the **same phone** opens the partner app → **Set new password**

## 3) How to test

1. Install a fresh build (deep links need a reinstall after native changes).
2. Open Sign In → Forgot password? → enter your partner email.
3. On the **same device**, open the email and tap the link.
4. Set a new password → Sign in.

## Notes

- Default Supabase email uses a **link**, not a 6-digit OTP.
- Opening the link on a different device (e.g. desktop browser) usually fails with PKCE.
- Message is intentionally generic if the email is unknown (“If an account exists…”).
