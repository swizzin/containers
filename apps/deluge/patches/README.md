# Patches

| patch | what it changes | why | upstream status |
|---|---|---|---|
| [`web-auth-bypass.patch`](web-auth-bypass.patch) | adds `web.conf`'s `auth_bypass_subnets`, a list of CIDRs (default `[]`) whose requests get an admin session | lets the box's own login front the web UI without a second password in the same pod; an empty list is exactly upstream behaviour | not upstream; Deluge has no equivalent setting |

The patch is applied to the pinned Deluge sdist in the runtime stage. Regenerate
it from `deluge/ui/web/auth.py` if a Deluge bump moves the hunks; the build
fails when it no longer applies.
