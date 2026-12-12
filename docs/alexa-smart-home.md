# Alexa Smart Home (manual skill + Lambda)

Controls selected Home Assistant entities with native Alexa voice commands, without a Home
Assistant Cloud (Nabu Casa) subscription. Real values (account ID, skill ID, domain) live in
the private config repo. This document uses placeholders such as `ha.example.com`.

## How it works

```
"Alexa, dim the lights"
  -> Alexa cloud (Smart Home skill, Dev stage)
  -> AWS Lambda  alexa-smart-home  (us-east-1)          services/alexa-smart-home
       POST https://ha.example.com/api/alexa/smart_home  Authorization: Bearer <linked token>
  -> reverse proxy (nginx, TLS)  ->  Home Assistant  alexa.smart_home
  <- response back the same way

Home Assistant -> api.amazonalexa.com/v3/events          (proactive state reports, "Send Alexa Events")
```

- **Account linking:** Home Assistant is the OAuth server (`/auth/authorize` and `/auth/token`).
  Alexa stores the linked HA user's tokens and refreshes them itself, then sends the access
  token inside every directive.
- **The Lambda holds no credentials.** It passes the directive's token through as a bearer
  token. It has no long-lived-token or debug mode. Certificate verification is always on, and it
  refuses redirects and non-HTTPS URLs. Its only setting is `BASE_URL`.
- **Logging:** the Lambda logs only the directive's namespace and name, the HTTP status and the
  duration. Tokens and request or response bodies are never logged.
- **Proactive events:** when the user links the skill, Alexa sends an `AcceptGrant`. Home
  Assistant exchanges that grant with Login with Amazon (LWA) using the skill's *messaging*
  client ID and secret, then pushes state changes to Alexa. This is needed for up-to-date state
  in the Alexa app and for routines triggered by Home Assistant devices.

## AWS resources (`terraform/environments/aws`)

| Resource | Purpose |
|---|---|
| `aws_lambda_function.alexa` | Python 3.15, arm64, 256 MB, 8 s timeout (Amazon's guidance: ≥256 MB, ≤8 s). Env: `BASE_URL`, `HA_TIMEOUT_SECONDS=6` |
| `aws_iam_role.alexa` + inline policy | Execution role. It may only create streams and put events in its own log group |
| `aws_cloudwatch_log_group.alexa` | `/aws/lambda/<function>`, 30-day retention |
| `aws_lambda_permission.alexa` | Principal `alexa-connectedhome.amazon.com` with `event_source_token` = skill ID: only that skill can invoke |
| `aws_budgets_budget.monthly` | Cost budget (credits excluded). Emails at 50% actual, 100% actual and 100% forecast. Alerts only |

- **Packaging:** `archive_file` zips `lambda_function.py` into the gitignored `.build/` folder
  with a fixed timestamp, so the hash changes only when the code changes.
- **Region:** English (US) skills need the Lambda in **us-east-1**. Home Assistant's docs warn
  that other regions fail silently and can break account linking.
- **Cost:** the Lambda stays within the always-free allowance (1M requests a month) and the logs
  are tiny. Expected cost is $0 a month. Budgets without actions are free.

## Prerequisites

- **Public HTTPS for Home Assistant on TCP 443** with a publicly trusted certificate (see
  `dns-and-certificates.md`).
- **An AWS account that can use us-east-1.**
  - Use the standard sign-up ("Sign up for AWS (advanced)",
    `https://signin.aws.amazon.com/signup?request_type=register`), with the **Paid plan**.
  - The newer Builder ID "projects" sign-up puts US accounts in us-east-2 and blocks Lambda in
    us-east-1, so it can't host this.
  - The Free plan closes the account after 6 months.
- **Account security:**
  - Root user: MFA (passkey), no access keys, IAM access to billing activated.
  - Admin IAM user: `AdministratorAccess` + `SignInLocalDevelopmentAccess`, passkey MFA, no
    access keys.
- **Amazon Developer account** on the **same Amazon login as the Echo devices**. Dev-stage skills
  only appear for that account.

### AWS CLI profiles (workstation, `~/.aws/config`)

```ini
[profile homelab]                 # `aws login --profile homelab` (browser, temporary credentials)
region = us-east-1

[profile homelab-tofu]            # what OpenTofu uses (AWS_PROFILE in <config>/aws.env.tpl)
credential_process = aws configure export-credentials --profile homelab --format process
region = us-east-1
```

`aws login` needs AWS CLI 2.32 or later. Its credentials refresh every 15 minutes for up to 12
hours; after that, run `aws login` again. The `credential_process` wrapper is AWS's documented
path for tools whose SDK doesn't read login sessions directly.

## Setup order

The skill ID is needed for the Lambda permission, and the Lambda ARN is needed for the skill's
endpoint. Create the skill first.

1. **Budget:** `scripts/tofu aws plan` → review → apply. Works before the skill exists if
   the Alexa resources are added later.
2. **Skill (developer console → Create Skill):**
   - name of your choice, locale **English (US)**, type **Smart Home**, hosting
     **Provision your own**
   - Alexa-hosted skills are discontinued, which doesn't affect this setup
   - copy the **Skill ID** into `aws.tfvars`
3. **Permissions → Send Alexa Events: on.**
   - Store the **Alexa Client Id / Client Secret** in the password manager.
   - Do this **before** linking; otherwise unlink and relink.
4. **Lambda:** `scripts/tofu aws plan` → review → apply. Output `alexa_lambda_arn`.
5. **Smart Home → Default endpoint:** the Lambda ARN. Leave the regional endpoints empty.
6. **Account Linking:**

   | Setting | Value |
   |---|---|
   | Allow linking from your app/website | Off |
   | Grant type | Auth Code Grant |
   | Web Authorization URI | `https://ha.example.com/auth/authorize` |
   | Access Token URI | `https://ha.example.com/auth/token` |
   | Client ID | `https://pitangui.amazon.com/` (US; trailing slash required) |
   | Secret | Any random value (Home Assistant doesn't check it); keep a copy |
   | Authentication scheme | Credentials in request body |
   | Scope | `smart_home` |
   | Domain list, default token expiration | Empty |

7. **Home Assistant configuration:**
   - Add `alexa: !include alexa.yaml` to `configuration.yaml`, then fill in `alexa.yaml` (example
     below) and `secrets.yaml`.
   - Check the configuration, then do a **full restart**.
8. **Dedicated HA user** for linking: non-admin, strong password, TOTP enabled.
9. **Link:**
   - Open the Alexa app → More → Alexa+ Store → ⚙ → Original Alexa Skills → Your Skills →
     **Dev**, pick the skill, then **Enable to use**.
   - Log in as the dedicated user.
   - Let discovery run, then skip "add to a group" (assign groups per device afterwards).
10. **Verify:**
    - The Lambda log shows `AcceptGrant -> HTTP 200`, then `Discover -> HTTP 200`.
    - HA's log shows no `Error calling LWA`.
    - Toggling a light in HA updates the Alexa app.

### Example `alexa.yaml`

```yaml
smart_home:
  locale: en-US
  endpoint: https://api.amazonalexa.com/v3/events      # North America
  client_id: !secret alexa_client_id                   # Send Alexa Events client, not the linking client
  client_secret: !secret alexa_client_secret
  filter:
    include_entities:                                  # explicit allowlist; nothing else is exposed
      - light.example_room_lights
      - script.example_activity
  entity_config:
    light.example_room_lights:
      name: Example Lights
      description: Example room overhead lighting
    script.example_activity:
      name: Movie Mode
      description: Prepare the room for a movie
```

- **Expose coordination scripts, not raw device power,** when devices must not run together
  (e.g. a TV and a projector).
- Home Assistant exposes scripts as **scenes**. "Alexa, turn on Movie Mode" runs one; "turn off"
  *stops a running script* and doesn't run it.
- **Natural phrases** ("watch a movie") are Alexa routines whose action activates the scene. Test
  them for clashes with Alexa's built-in video commands.

## Operations

```sh
aws login --profile homelab
aws logs tail /aws/lambda/alexa-smart-home --profile homelab-tofu --since 1h --follow
scripts/tofu aws plan -out="$HOMELAB_CONFIG/aws.tfplan"     # after any code change; review, then apply
(cd services/alexa-smart-home && python3 -I -m unittest -v)
```

- **Changing exposed entities:**
  1. Edit `alexa.yaml` and restart HA.
  2. Say "Alexa, discover devices", or wait for the next discovery.
  3. Delete removed devices in the Alexa app.
- **Lambda runtime:** check the [runtime deprecation
  table](https://docs.aws.amazon.com/lambda/latest/dg/lambda-runtimes.html) yearly. Python 3.15
  is supported until mid-2029.
- **Revoking access:** delete the linked user's Alexa refresh token in HA (Profile → Security →
  Refresh tokens), or disable the skill in the Alexa app.

## Troubleshooting

| Symptom | Cause / fix |
|---|---|
| HA log: `Error calling LWA to get auth token` | Messaging client ID or secret wrong. Check for stray spaces inside quotes in `secrets.yaml` and that you didn't use the linking values. Fix it, restart HA, then **disable and re-enable** the skill (the grant code is single-use). |
| HA log: `ChangeReport ... INVALID_ACCESS_TOKEN_EXCEPTION` | No valid grant yet (see the row above). Expected until linking succeeds. |
| HA log: `Token Invalid and no Refresh Token Available` | Disable and re-enable the skill, then restart HA. |
| Alexa: "device is unresponsive" / Lambda log `unreachable` | HA or the proxy is down, or DNS or the certificate is broken. Check `https://ha.example.com` from outside. |
| Lambda log `HTTP 401` / `INVALID_AUTHORIZATION_CREDENTIAL` | Linked token rejected: relink. **Each 401 counts toward HA's IP ban** for the Lambda's AWS address. Check `ip_bans.yaml` and remove AWS addresses if needed. |
| Linking fails or the skill is missing in the app | Wrong region (must be us-east-1), or the Alexa app is signed in with a different Amazon account than the developer console. |

Don't enable debug logging for `homeassistant.components.alexa`: it logs full directives, which
include access tokens, and the LWA client secret. Never test the Lambda with a made-up token,
for the IP-ban reason above. A directive with **no** token is answered by the Lambda itself and
is safe.

## Rollback

| Goal | Action |
|---|---|
| Stop Alexa control immediately | Disable the skill in the Alexa app, or remove the Lambda permission (`aws_lambda_permission.alexa`) |
| Remove the integration | Disable the skill, remove `alexa:` from HA and restart, then run `scripts/tofu aws destroy`. The budget can stay. |
| Hide one device | Remove it from `include_entities`, restart HA, then delete it in the Alexa app |
