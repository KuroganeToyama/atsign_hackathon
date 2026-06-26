# Intel Pipeline — Competitive Intelligence on the Atsign Platform

A multi-agent system that researches a company on demand.
All inter-agent communication is end-to-end encrypted via the Atsign Platform.
A Rogue Agent demo shows runtime authorization rejection logged to the Admin audit view.

---

## Architecture

```
User → Orchestrator → Researcher (Tavily + Claude)
                   → Writer (Claude streaming)
Admin → Authorization Registry (read by Orchestrator)
Orchestrator → Audit Logger (cumulative audit_log.intel key, read by Admin)
Rogue Agent (blocked by Orchestrator auth check → logged as AUTH REJECTED)
```

---

## Atsign Assignments

Six atsigns are required. Audit Logger must use its own atsign because it runs in a
separate process from the Orchestrator and they cannot share the same Hive storage.

| # | Actor | Role | Atsign |
|---|---|---|---|
| 1 | Orchestrator | Central coordinator | e.g. `@orchestrator` |
| 2 | Researcher | Tavily + Claude summariser | e.g. `@researcher` |
| 3 | Writer | Claude report generator | e.g. `@writer` |
| 4 | Audit Logger | Receives events, writes cumulative log | e.g. `@auditlogger` |
| 5 | Admin / User | App login (role selected at runtime) | e.g. `@analyst` |
| 6 | Rogue Agent | Demo threat actor (NOT in registry) | e.g. `@rogue` |

> Admin and User can be the same atsign — the app lets you switch roles after login.

Namespace for all keys: **`intel`**

---

## AtKey Schema

| Purpose | Key | sharedBy | sharedWith |
|---|---|---|---|
| User → Orchestrator query | `research_query.intel` | `@user` | `@orchestrator` |
| Orchestrator → User findings | `findings_brief.intel` | `@orchestrator` | `@user` |
| User → Orchestrator approval | `approval_decision.intel` | `@user` | `@orchestrator` |
| Orchestrator → User report | `final_report.intel` | `@orchestrator` | `@user` |
| Admin → Orchestrator revocation | `revocation_signal.intel` | `@admin` | `@orchestrator` |
| Authorization registry | `authorized_agents.intel` | `@admin` | `@orchestrator` |
| Real-time audit event | `audit_event.intel` | `@orchestrator` | `@admin` |
| Cumulative audit log | `audit_log.intel` | `@orchestrator` | `@admin` |

The `audit_log.intel` key is a JSON array that the Orchestrator appends to on every
event (capped at 200 entries). The Admin app fetches it on demand with
`useRemoteAtServer: true`, bypassing stale local cache.

---

## JSON Payload Schemas

### research_query
```json
{
  "type": "research_query",
  "queryId": "<uuid>",
  "company": "Anthropic",
  "submittedAt": "2025-01-01T00:00:00Z",
  "userAtsign": "@user"
}
```

### findings_brief
```json
{
  "type": "findings_brief",
  "queryId": "<uuid>",
  "company": "Anthropic",
  "summary": "One paragraph summary...",
  "keyPoints": ["Point 1", "Point 2"],
  "sources": [{"title": "...", "url": "...", "snippet": "..."}],
  "generatedAt": "2025-01-01T00:00:00Z",
  "researcherAtsign": "@researcher"
}
```

### approval_decision
```json
{
  "type": "approval_decision",
  "queryId": "<uuid>",
  "decision": "approved",
  "userAtsign": "@user",
  "decidedAt": "2025-01-01T00:00:00Z"
}
```

### final_report
```json
{
  "type": "final_report",
  "queryId": "<uuid>",
  "company": "Anthropic",
  "reportMarkdown": "# Intelligence Report\n...",
  "generatedAt": "2025-01-01T00:00:00Z",
  "writerAtsign": "@writer"
}
```

### audit_event
```json
{
  "type": "audit_event",
  "eventId": "<uuid>",
  "eventType": "auth_check_fail",
  "actorAtsign": "@rogue",
  "queryId": "<uuid-or-null>",
  "detail": "Unauthorized research_query rejected",
  "timestamp": "2025-01-01T00:00:00Z",
  "metadata": {}
}
```

**eventType values:** `auth_check_pass`, `auth_check_fail`, `task_dispatched`,
`findings_received`, `approval_received`, `report_delivered`, `revocation_received`

### revocation_signal
```json
{
  "type": "revocation_signal",
  "targetAtsign": "@researcher",
  "adminAtsign": "@admin",
  "reason": "Compromised",
  "revokedAt": "2025-01-01T00:00:00Z"
}
```

### Authorization Registry (value of `authorized_agents.intel`)
```json
{
  "version": 1,
  "updatedAt": "2025-01-01T00:00:00Z",
  "agents": {
    "@researcher": { "label": "Researcher", "authorizedAt": "...", "roles": ["researcher"] },
    "@writer":     { "label": "Writer",     "authorizedAt": "...", "roles": ["writer"] },
    "@user":       { "label": "Analyst",    "authorizedAt": "...", "roles": ["user"] }
  }
}
```

---

## Environment Variables

Every agent process needs `ORCHESTRATOR_ATSIGN`. Additional variables per agent:

| Variable | Used by | Purpose |
|---|---|---|
| `ORCHESTRATOR_ATSIGN` | Researcher, Writer, Audit Logger, Rogue Agent | AtRpc allowlist / notification target |
| `RESEARCHER_ATSIGN` | Orchestrator | AtRpc call target |
| `WRITER_ATSIGN` | Orchestrator | AtRpc call target |
| `ADMIN_ATSIGN` | Orchestrator, Audit Logger | Auth registry owner / audit log recipient |
| `AUDIT_LOGGER_ATSIGN` | Orchestrator | Audit event notification target |
| `TAVILY_API_KEY` | Researcher | Tavily web search |
| `CLAUDE_API_KEY` | Researcher, Writer | Anthropic Claude API |

---

## Running Locally (PowerShell)

The app targets **Flutter Windows desktop** (not web), because the Atsign SDK's
`at_chops` package uses `dart:ffi` for post-quantum crypto, which is unavailable
on Flutter Web.

### Step 0 — Set shared env vars once per terminal session

```powershell
$env:ORCHESTRATOR_ATSIGN = "@orchestrator"
$env:RESEARCHER_ATSIGN   = "@researcher"
$env:WRITER_ATSIGN       = "@writer"
$env:ADMIN_ATSIGN        = "@admin"
$env:AUDIT_LOGGER_ATSIGN = "@auditlogger"
$env:TAVILY_API_KEY      = "tvly-xxx"
$env:CLAUDE_API_KEY      = "sk-ant-xxx"
```

### Step 1 — Start all agents (separate terminals)

```powershell
# Terminal 1 — Orchestrator
cd agents/orchestrator
dart run bin/orchestrator.dart --atsign "@orchestrator" --key-file "C:\Users\you\.atsign\keys\@orchestrator_key.atKeys"

# Terminal 2 — Researcher
cd agents/researcher
dart run bin/researcher.dart --atsign "@researcher" --key-file "C:\Users\you\.atsign\keys\@researcher_key.atKeys"

# Terminal 3 — Writer
cd agents/writer
dart run bin/writer.dart --atsign "@writer" --key-file "C:\Users\you\.atsign\keys\@writer_key.atKeys"

# Terminal 4 — Audit Logger
cd agents/audit_logger
dart run bin/audit_logger.dart --atsign "@auditlogger" --key-file "C:\Users\you\.atsign\keys\@auditlogger_key.atKeys"
```

> **Important:** Always quote atsigns in PowerShell (`"@foo"` not `@foo`).
> Without quotes, PowerShell treats `@foo` as array splatting.

### Step 2 — Run the Flutter Windows app

```powershell
cd app
flutter run -d windows
```

Upload your `.atKeys` file → Role Select → choose **Analyst** or **Administrator**.

**First-time setup (Admin role):**
1. Open the app as Admin, go to the **Agent Roster** tab.
2. Add the Researcher, Writer, and User atsigns via the Authorize form.
3. This writes the authorization registry to the Orchestrator's secondary server.
   Agents will be rejected until this step is done.

### Step 3 — Demo the Rogue Agent

In a new terminal (with `ORCHESTRATOR_ATSIGN` set):

```powershell
$env:ORCHESTRATOR_ATSIGN = "@orchestrator"
cd agents/rogue_agent
dart run bin/rogue_agent.dart --atsign "@rogue" --key-file "C:\Users\you\.atsign\keys\@rogue_key.atKeys"
```

The rogue agent sends a `research_query` from its unlisted atsign. The Orchestrator
checks the registry, finds no match, and logs an `auth_check_fail` event.

In the Admin Dashboard → **Audit Log** tab, click **Refresh** to see the red
`AUTH REJECTED` entry with the rogue atsign as the actor.

---

## Orchestrator Authorization Cache

The Orchestrator reads `authorized_agents.intel` on each inbound notification,
caching for 30 seconds (`AuthorizationCache` with `_ttl = Duration(seconds: 30)`).
A `revocation_signal` notification immediately invalidates the cache so the next
request uses a fresh read from the secondary server.

---

## Getting Atsign Starter Packs

Visit [my.atsign.com](https://my.atsign.com) to claim free atsigns (Starter Pack).
You need **six**: Orchestrator, Researcher, Writer, Audit Logger, Admin/User, and
one for the Rogue Agent demo. The Audit Logger cannot share an atsign with the
Orchestrator — they would conflict on the same Hive storage file.
