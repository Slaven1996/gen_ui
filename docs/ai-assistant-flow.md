# AI assistant — end-to-end flow

How one chat message becomes a rendered answer, how a conversation is saved and restored, and which layer calls which.

The same flows as UML sequence diagrams, one page each (overview, preparing the request, the model–tool loop, rendering, `lookup`, forms, dashboard drafts, a new chat and its title, open/rename/delete/stop), are in [`ai-assistant-sequence-diagrams.drawio`](ai-assistant-sequence-diagrams.drawio): open it in [app.diagrams.net](https://app.diagrams.net/) (File → Open from → Device).

## The tools

| Tool | Roles (`TOOL_ROLES`) | `execute` calls | Renders in the chat | "Open in new tab" |
|---|---|---|---|---|
| `listAlarms` | ADMIN, USER | `AlarmsService.list` | `AlarmsTable` · a click opens the alarm's detail sheet (`AlarmDetail`: acknowledge, clear, chart, timeline) | `/alarms` |
| `listAlarmRules` | ADMIN, USER | `AlarmDefinitionsService.list` | `DefinitionsTable` · a click opens the rule's detail sheet · admins: edit, delete, enable/disable | `/alarm-rules` |
| `listLogbookEntries` | ADMIN, USER | `LogbookService.list` | `LogbookTable` · authors edit, authors and admins delete | `/logbook` |
| `showShiftCalendar` | ADMIN, USER | checks `userId` against the prompt's people and former-people lists and `templateId` against the shift template list; `ShiftsService.calendar` (shifts and staffing gaps in the plant's time). Claude reads a month's own days only (the grid's padding weeks left out), at most 60 shifts, every gap, and `deactivated` (people whose shifts count as unfilled) | `ShiftCalendar` with `controls={false}`: the period Claude chose, no navigation, view switches or filters · admins: the shift and gap actions | `/shifts` |
| `showOnDuty` | ADMIN, USER | `ShiftsService.onDuty`, keeping only the half asked for (`when`: now or next) | `OnDutyStrip` with `only`: one half of the page's strip, its own card with the link in the corner | `/shifts` |
| `listDevices` | ADMIN, USER | `DevicesService.list` | `DevicesTable` · a click opens the device's detail sheet · admins: edit, delete | `/devices` |
| `listTags` | ADMIN, USER | `TagsService.list` | `TagsTable` · a click opens the tag's detail sheet · chart; admins: add rule, edit, delete | `/tags` |
| `listAssets` | ADMIN, USER | `AssetsService.list` (open alarms from the prompt's asset tree) | `AssetsTable` · a click opens the asset's page; admins: edit, delete | `/assets` |
| `listUsers` | ADMIN, USER | `UsersService.list` | `UsersTable` · admins: make admin, deactivate, reactivate | `/users` |
| `plotTags` | ADMIN, USER | checks `tagIds` against the prompt's tag list; `TelemetryService.window` (bucket width) and `.stats` (min, max, avg, last per tag) | `TelemetryExplorer`: the Graphs page's filter bar and chart, no stats table · filters change it in place and the link follows them | `/graphs`, with the filters as they are now |
| `showAlarm` | ADMIN, USER | `AlarmsService.get` (no pick list: the id comes from an earlier `listAlarms` result, whose rows carry it; an unknown id is an error telling Claude to list the alarms first) | `AlarmDetail` in a `DetailCard`: the Alarms page's detail sheet as a card of its own, the link beside its title | `/alarms?alarm=…`, with the sheet open |
| `showAlarmRule` | ADMIN, USER | checks `ruleId` against the prompt's rule list; `AlarmDefinitionsService.get` | `DefinitionDetail` in a `DetailCard` · admins: edit, enable/disable | `/alarm-rules?rule=…` |
| `showDevice` | ADMIN, USER | checks `deviceId` against the prompt's device list; `DevicesService.get` | `DeviceDetail` in a `DetailCard` · admins: edit | `/devices?device=…` |
| `showTag` | ADMIN, USER | checks `tagId` against the prompt's tag list; `TagsService.get`, plus the counts of its rules and open alarms | `TagDetail` in a `DetailCard` · chart; admins: add rule, edit | `/tags?tag=…` |
| `createDashboard` | ADMIN, USER | nothing is saved: checks each widget against its type (`WIDGET_CONFIG_SCHEMAS`) and its `tagId`/`tagIds`/`assetId` against the prompt's lists, and tells Claude what each widget still lacks | a preview with the Dashboard page's `DashboardGrid` and widgets, read-only, with *Not created yet* or *Created* (read from the dashboards); once created, the saved dashboard as it is now | `/dashboard?conversationId=…&toolCallId=…`: the draft, unsaved, in edit mode; once saved, `/dashboard?board=…` |
| `listAuditLogs` | ADMIN (checked again in `execute`) | `AuditService.list` | `AuditTable` · read-only | `/audit` |
| `createUser` | ADMIN (checked again in `execute`) | nothing: opens the form | the Add user form (`CreateUserForm`), inside the answer | `/users`, once saved |
| `createAlarmRule` | ADMIN (checked again in `execute`) | checks `tagId` against the prompt's tag list | the New alarm rule form (`DefinitionForm`), inside the answer | `/alarm-rules`, once saved |
| `editAlarmRule` | ADMIN (checked again in `execute`) | checks `ruleId` against the prompt's rule list; `AlarmDefinitionsService.get` for Claude's copy | the Edit alarm rule form, loaded with the rule as it is now | `/alarm-rules`, once saved |
| `createDevice` | ADMIN (checked again in `execute`) | checks `assetId` against the prompt's asset tree | the Register a device form (`DeviceForm`), inside the answer | `/devices`, once saved |
| `editDevice` | ADMIN (checked again in `execute`) | checks `deviceId` against the prompt's device list (and a new `assetId` against the tree); `DevicesService.get` for Claude's copy | the device's edit form, loaded with the device as it is now | `/devices`, once saved |
| `createTag` | ADMIN (checked again in `execute`) | checks `deviceId` against the prompt's device list | the New tag form (`TagForm`), inside the answer | `/tags`, once saved |
| `editTag` | ADMIN (checked again in `execute`) | checks `tagId` against the prompt's tag list; `TagsService.get` for Claude's copy | the tag's edit form, loaded with the tag as it is now | `/tags`, once saved |
| `createAsset` | ADMIN (checked again in `execute`) | checks `parentId` against the prompt's asset tree | the New asset form (`AssetForm`), inside the answer | `/assets`, once saved |
| `editAsset` | ADMIN (checked again in `execute`) | checks `assetId` against the prompt's asset tree, and a new `parentId` too (not the asset itself or anything below it); `AssetsService.get` for Claude's copy | the asset's edit form, loaded with the asset as it is now | `/assets`, once saved |
| `createLogbookEntry` | ADMIN, USER | checks `assetId` against the prompt's asset tree | the Write in the logbook form (`EntryForm`), inside the answer | `/logbook`, once saved |
| `editLogbookEntry` | ADMIN, USER (only the entry's author, checked again in `execute`) | checks `entryId` against the prompt's list of the user's own entries; `LogbookService.get` for Claude's copy | the entry's edit form, loaded with the entry as it is now | `/logbook`, once saved |
| `scheduleShift` | ADMIN (checked again in `execute`) | checks `userId` against the people list and `templateId` against the active shift templates; `ShiftsService.occurrences` refuses a repeat the form couldn't save; with both a person and a shift, `clashesFor` lists the shifts of theirs it would overlap (`clashes`) | the Schedule a shift form (`ScheduleShiftForm`), inside the answer | `/shifts`, once saved |
| `editShift` | ADMIN (checked again in `execute`) | finds the shift by person + plant day (+ template) with `ShiftsService.findStarting`; none or several is an error naming what that person has that day (the person may be from `<former-people>`); a one-off is always `scope: one`; `ShiftsService.updateClashes` lists the shifts the changes would overlap, as Save would find them | the shift's edit form (`EditShiftForm`), loaded through `GET /shifts/assignments/:id` | `/shifts`, once saved |
| `removeShift` | ADMIN (checked again in `execute`) | finds the shift as `editShift` does; returns its `seriesId` so the outcome can count what is left | the calendar's remove confirmation (`RemoveShiftForm`), loaded through `GET /shifts/assignments/:id` | `/shifts`, once removed |
| `copyShiftWeek` | ADMIN (checked again in `execute`) | checks the people and template ids; resolves the week (default: this plant week); `ShiftsService.previewCopy` refuses a week with nothing to copy or too much, and returns how many shifts the copy makes (`copies`) and the overlaps that would stop it (`clashes`) | the Copy week form (`CopyWeekForm`), inside the answer | `/shifts`, once saved |
| `createShiftTemplate` | ADMIN (checked again in `execute`) | refuses a name another template has and two staffing rules for one role on a weekday (`coverageOverlap`) | the New shift template form (`TemplateForm`), inside the answer | `/shifts`, once saved |
| `editShiftTemplate` | ADMIN (checked again in `execute`) | checks `templateId` against the shift template list and the changes as for a new template; `ShiftsService.getTemplate` for Claude's copy | the template's edit form, loaded with the template as it is now | `/shifts`, once saved |
| `editDisplayName` | ADMIN, USER (own account only: it takes no user id) | nothing to check: returns the caller's name as it is now, for Claude and the outcome's diff; the outcome checks that the saved account is the caller's | the Profile page's display name form (`DisplayNameForm`), inside the answer, saving through `PATCH /api/profile` | `/profile`, once saved |
| `changePassword` | ADMIN, USER (own account only: it takes no input at all) | nothing: opens the form; the passwords are typed into it, never into the chat | the Profile page's Change password form (`PasswordForm`), inside the answer, saving through `POST /api/profile/password` | `/profile`, once saved |
| `lookup` | ADMIN, USER (offered only when a list was left out of the prompt) | `TagsService`, `DevicesService` or `AlarmDefinitionsService.options(assetId)` → `tagLines`, `deviceLines` or `ruleLines` (`pick-list-lines.ts`): the list's own lines, all of them or those at the asset | nothing: a helper Claude calls for itself, saved and replayed like any call | — |

**Lists too long for the prompt.** The checks "against the prompt's … list" above hold while that list is in the prompt. A device, tag or alarm rule list longer than `AI_PICK_LIST_INLINE_MAX` (100) is left out (`FilterOptions.deferred`), and the prompt says so in one line. Claude then calls `lookup` for the asset the user named, reads the same lines the list would have had (`toModelOutput` sends them as text: `<tags at="Riverside Pumping Station">…`), and fills the next tool's id from them, in the following step. With no asset named, it gets the whole list. The list is still loaded on the server, only left out of the prompt, so `idChecks` checks those ids as before, and a deleted record's error says to use an id from a new lookup. The call is a helper tool (`HELPER_TOOL_NAMES`): it is saved with the answer like any tool part, so on later turns Claude reads it back from the cached history and reuses its ids, but the chat skips it (`isHelperToolPart` in `chat-message.tsx`) and shows *Thinking…* until something visible arrives. Old lookups are never pruned from the history: that would change it, and the cache would be lost.

The list tools all work the same way, so the diagrams below follow `listUsers`. Swap in another list tool and the flow is identical. `plotTags` does too, with a chart for the table: Claude reads per-tag stats instead of rows, and the chart fetches its buckets from `GET /api/telemetry/series` like the Graphs page. Its tag list is in every prompt, since the tool is offered to everyone. So do the two shift tools, with the Shifts page's calendar and on-duty strip for the table: Claude reads a summary (up to 60 shifts and every staffing gap, or the people on duty), and the component fetches its own data like the page. Unlike the chart, they carry no filters of their own: the calendar shows the period Claude chose, and "Open in new tab" is the way to look further. The four details cards follow it too, for one record: Claude reads that record (names instead of ids), and the card is the detail component the record's table opens in its side sheet on a row click, loading the record through the same `GET /api/<things>/:id`. It is read-only for Claude: "tell me about the PS-01 RTU" shows the card, "edit the PS-01 RTU" opens the edit form, and each tool's description points to the other. The card's buttons are the user's (Edit for admins goes through the same dialog as the row menu). The nineteen form tools open a form instead of a table and never write anything themselves; they have [their own section](#4-forms-in-the-chat-open-save-record). `createDashboard` doesn't write either: it previews a whole dashboard that the user saves on the Dashboard page ([section 5](#5-dashboards-from-the-chat-preview-draft-save)).

Example request: *"Get me all admins, and also users named John."*

## 1. One message: request → tools → database → stream → render

```mermaid
flowchart TD
  subgraph FE1["1 · Frontend: send"]
    U(["User: 'Get me all admins, and also users named John'"])
    TH["ChatThread · sendMessage(text)"]
    PREF{{"Settings · assistant-preferences<br/>model · effort · 'Generate UI components'"}}
    CTX["browserTimeZone<br/>the browser's IANA time zone"]
    TR["chat-store transport<br/>body: id, trigger, the new message only,<br/>timeZone, generateUi, model, effort"]
    AF["authFetch<br/>Bearer access token · refresh + retry once on 401"]
    U --> TH --> TR
    PREF --> TR
    CTX --> TR
    TR --> AF
  end

  AF -- "POST /api/ai/chat" --> GUARD

  subgraph BE1["2 · Backend: prepare"]
    GUARD["JwtAuthGuard · any signed-in role"]
    CTRL["AiController.chat<br/>ChatRequestSchema validates the body<br/>AbortController tied to response close"]
    KEY{"ANTHROPIC_API_KEY set?"}
    E503["503 · AI is not configured"]
    HIST["ConversationsService.messages(id, user)<br/>another user's id → 404"]
    MERGE["submit: append the message<br/>regenerate: drop a trailing answer<br/>full chat → 400 CHAT_FULL, question not saved:<br/>200 messages, or the latest answer reached AI_CONTEXT_LIMIT tokens"]
    VAL["safeValidateUIMessages against the tool schemas<br/>last message must be the user's<br/>it gets metadata.createdAt = now (also on Try again)"]
    SAVE1["ConversationsService.start: save the conversation<br/>the question survives a failed model call<br/>a new chat: its row is created, titled with the question,<br/>and Claude Haiku writes it a short title meanwhile"]
    PROMPT["buildInstructions<br/>the standing instructions (an admin's from assistant_instructions, else DEFAULT_INSTRUCTIONS):<br/>generic rules + app map + guardrails (English/Serbian only, off-topic)<br/>+ components or text-only section<br/>+ every asset and active person with ids (the dropdowns' choices)<br/>+ with components on: the forms section, the lists the offered forms take:<br/>for admins every device, tag and alarm rule, for everyone their own latest logbook entries, with ids<br/>+ with components off: the role's forms by title, and the switch that opens them<br/>+ the forms the role can't open, and which role can<br/>+ the user's name and role<br/>three system blocks: rules + session note + format + forms (cached) · pick lists (cached) · user<br/>no clock: that would change every minute and lose the cached history after it"]
    ROLES["AiTools.activeFor(user, generateUi)<br/>TOOL_ROLES · the chat's @Roles<br/>form tools only with components on"]
    CALL["streamText<br/>Claude Haiku 5.5 · effort + adaptive thinking (effort off, the default: no thinking, at low)<br/>earlier answers without their thinking (withoutThinking)<br/>instructions · tools · cacheControl up to the last message<br/>history: each question starts with its session block (withSessionStamps):<br/>when it was sent, on the user's clock and the plant's<br/>activeTools · stopWhen AI_MAX_STEPS<br/>cut off after SILENCE_TIMEOUT_MS without output · abortSignal"]
    GUARD --> CTRL --> KEY
    KEY -- no --> E503
    KEY -- yes --> HIST --> MERGE --> VAL --> SAVE1
    SAVE1 --> PROMPT --> CALL
    SAVE1 --> ROLES --> CALL
  end

  CDB[("PostgreSQL · conversations<br/>messages as jsonb")]
  CDB -.->|stored messages| HIST
  SAVE1 --> CDB

  CALL -- "request" --> LLM

  subgraph AI["3 · Vercel AI SDK and Claude"]
    LLM{"Claude decides"}
    OFF["Unrelated to the app, or not English/Serbian<br/>a short polite refusal, no tool call"]
    CALLS["Parallel tool calls in one step<br/>listUsers title 'Admins', role ADMIN<br/>listUsers title 'Users named John', search 'John'"]
    FINAL["Final text<br/>components on: one short sentence<br/>components off: Markdown table"]
    LLM -- "off-topic or other language" --> OFF
    LLM -- "needs data" --> CALLS
    LLM -- "has tool results" --> FINAL
  end

  CALLS -- "SDK runs each execute" --> EXEC

  subgraph BE2["4 · Backend: tool execution, once per call"]
    EXEC["AiTools · listUsers.execute<br/>ListUsersQuerySchema.parse(filters, user's time zone, pageSize 20)"]
    SVC["UsersService.list"]
    REPO["UsersRepository.list · Prisma"]
    DB[("PostgreSQL · users")]
    RES["Tool result<br/>total + up to 20 rows: name, email, role, status"]
    EXEC --> SVC --> REPO --> DB
    DB --> RES
  end

  RES -- "next step: results go back to Claude" --> LLM

  subgraph BE3["5 · Backend: stream and save"]
    UIS["toUIMessageStream<br/>message ids · metadata: model, effort, createdAt, generateUi, finishReason,<br/>contextTokens + contextLimit after each model call (the context meter)"]
    SSE["pipeUIMessageStreamToResponse<br/>Server-Sent Events"]
    ONEND["onEnd: save the full conversation (finish: never re-creates a deleted chat)<br/>also after Stop or a closed tab<br/>a tool call cut off mid-run is saved as stopped<br/>a new chat: its title, unless the user renamed it<br/>the response ends after this"]
    UIS --> SSE
    UIS --> ONEND
  end

  ONEND --> CDB
  OFF --> UIS
  CALLS -- "tool input streams as it is generated" --> UIS
  RES --> UIS
  FINAL --> UIS

  SSE -- "text/event-stream" --> CHAT

  subgraph FE2["6 · Frontend: render the parts"]
    CHAT["useChat · message.parts"]
    KIND{"part type"}
    MD["text → Markdown"]
    RSN["reasoning → collapsed Reasoning"]
    MODE{"message.metadata.generateUi"}
    SKEL["input-streaming → skeleton"]
    VIEW["input complete → card titled 'Admins'<br/>UsersTable built from the tool input<br/>every column · row actions for admins<br/>Open in new tab ↗ /users?role=ADMIN"]
    ERR["output-error → alert"]
    LINE["components off → one muted line<br/>'Admins · 2 found · Open in new tab ↗'"]
    CHAT --> KIND
    KIND -- text --> MD
    KIND -- reasoning --> RSN
    KIND -- "tool-listUsers" --> MODE
    MODE -- on --> SKEL --> VIEW
    MODE -- on --> ERR
    MODE -- off --> LINE
  end

  VIEW -- "live fetch, same as the Users page<br/>GET /api/users?role=ADMIN · pageSize 5" --> UCTRL
  UCTRL["UsersController.list<br/>@Roles ADMIN, USER"] --> SVC
```

**Reading it:**
- **Only the `3 · Claude` box is AI-driven.** Everything else is ordinary, deterministic code; see [Who decides what](#who-decides-what).
- **Two data paths reach `UsersService`.** The tool's `execute` gives Claude up to 20 rows to reason over. The table in the chat fetches its own data through the REST API, exactly like the Users page, so it pages, sorts and authorizes the same way.
- **The tool input is a page query.** Apart from `title`, every field of `listUsers` (`search`, `role`, `status`, `lastSignIn`) is also a `/users` URL parameter. That is why "Open in new tab" can reproduce the table as a full page.
- **Dates are the user's.** The request carries the browser's time zone. The session block at the start of the latest question states the current date, time and UTC offset there, so Claude can turn "signed in yesterday" into `lastSignIn: 2026-09-28`, and the tool, the chat table and the Users page all read that date as the same local day. The alarm, logbook and audit tools take a window instead: "alarms raised yesterday" becomes `from: 2026-09-28T00:00:00+02:00, to: 2026-09-29T00:00:00+02:00`.
- **Shift dates are the plant's.** Shift templates and the shift calendar run on `SHIFT_TIME_ZONE`, not the browser's zone, so the session block has a second line, `Plant:`, with the date and time there. The shift tools' date fields point to it: "tonight's night shift" is today on the plant's calendar.
- **Ids from the dropdowns' own lists.** Where a page filters with a dropdown or the asset tree (`assetId` on alarms, alarm rules, logbook, devices and tags; `ancestorId` and `parentId` on assets; `authorId` on the logbook; `actorId` on the audit log; `tagIds` on Graphs, from the tag list; `userId` and `templateId` on Shifts, from the people and shift template lists), the tool takes the same ids. Every request's prompt lists the choices those dropdowns offer (`AiTools.filterOptions()`: `AssetsService.tree()` and `UsersService.options()`), each with its id. Claude matches "hilcrest" to Hillcrest Reservoir and writes its id, so the chat table, "Open in new tab" and the page's dropdown all show that asset. If a name fits several entries, Claude asks which one. A tool rejects an id that isn't on the lists, and Claude tries again. A device, tag or rule list too long for the prompt is looked up instead ([`lookup`](#the-tools)).
- **Parallel calls.** Claude can emit several tool calls in one step; each renders as its own titled table, in order. The SDK runs them at the same time once Claude has written them all, each result streams to the chat as soon as its own call finishes, and the next step starts when all are done.
- **Actions work in the chat.** The chat table has the page's row actions for the user's role; a click on an alarm opens the same sheet as on the Alarms page. A change refreshes every table of that kind on screen; the rows Claude read earlier stay as they were in the conversation.

## Who decides what

| Step | Decided by | Where |
|---|---|---|
| Which effort answers (the model is Claude Haiku 5.5, the only one) | the user (effort picker) | `assistant-preferences.ts` → request body |
| Which tools may be offered | code: role map (the audit tool and the form tools are admin-only, except the logbook forms and the two for your own account; form tools need components on) | `TOOL_ROLES`, `activeFor` in `ai.tools.ts` |
| The standing instructions at the head of the prompt | admins (Settings page) | `assistant_instructions`, else `DEFAULT_INSTRUCTIONS` in `system-prompt.ts` |
| Answer, refuse (off topic or not English/Serbian) or look something up | **Claude** | steered by the system prompt (`system-prompt.ts`) |
| Which tool, with which filters, how many in parallel | **Claude** | steered by the tool descriptions in `assistant.ts` |
| Which device, tag and rule lists are left out of the prompt | code: their length | `AI_PICK_LIST_INLINE_MAX`, `filterOptions` in `ai.tools.ts` |
| What to look up in a list left out, and which of its records the user means | **Claude** | steered by `lookup`'s description and the prompt's note |
| Validating the tool input and running the query | code | AI SDK + `ListUsersQuerySchema` → `UsersService` |
| The wording of the answer | **Claude** | from the tool results |
| Which component draws a tool call, and its data | code | `lib/tool-renderers.ts` registry, one body per tool in `components/tool-bodies/`; the table fetches via the REST API |
| Row actions in that component | code: the user's role | each feature's `hooks/use…Actions` hook (users, alarms, devices, tags, assets, logbook, shifts); the detail sheet each table opens on a row click, with the same hooks' buttons |
| Saving and restoring the conversation | code | `conversations.service.ts`, `store/chat-store.ts` |
| Which form to open, pre-filled with what, on which record | **Claude** | steered by the form tools' descriptions; ids from the prompt's pick lists |
| Saving the form | **the user**, through the page's REST endpoint | the page's own hook: `useCreateUser`, `useSaveAlarmDefinition`, `useSaveDevice`, `useSaveTag`, `useSaveAsset`, `useSaveLogbookEntry`, `useCreateAssignments`, `useUpdateAssignment`, `useCopyWeek`, `useSaveTemplate` |
| Recording what the user did with a form | code | `ai-forms.service.ts`, `hooks/use-record-form-outcome.ts` |
| Which dashboard to put together: widgets, sizes, filters, name | **Claude** | steered by `createDashboard`'s descriptions; ids from the prompt's pick lists |
| Completing and saving that dashboard | **the user**, on the Dashboard page | `POST /api/dashboards` with the draft as `source` |
| Whether a draft was saved, and as what | code: read from the dashboards | `dashboard-drafts.service.ts`, `DashboardsService.createdFrom` |

## 2. Chats: new, open, switch, rename, delete, sign out

Every user has any number of chats. A panel on the right of the Assistant page lists them (`components/chat-nav.tsx`: *New chat* and a search by title, then the chats, latest activity first, a page of 30 at a time as the list scrolls; `GET /api/ai/conversations`, with `search`). The top bar's button (`components/chat-nav-toggle.tsx`) hides the panel, which the browser remembers; on a screen narrower than 1280px it opens the list as a sheet instead. The open chat is in the URL: `/assistant` is a new chat, `/assistant?chat=<id>` a saved one.

```mermaid
flowchart TD
  NEW(["New chat · /assistant"]) --> DRAFT["the draft: new Chat with a random UUID<br/>nothing saved, not in the list"]
  DRAFT --> SEND(["First message"])
  SEND --> URL["URL → ?chat=id (replace)<br/>the same Chat stays on screen"]
  SEND --> ROW["POST /api/ai/chat · start() creates the row,<br/>titled with the question"]
  ROW --> LIST1["the response arrives → the list refetches<br/>the chat is at the top"]
  ROW --> TITLE["Claude Haiku writes a short title meanwhile, with no thinking<br/>saved in onEnd, before the response ends"]
  TITLE --> LIST2["the answer ends → the list refetches<br/>the chat has its title"]
  PICK(["A chat in the list · ?chat=id"]) --> MEM{"In this tab's memory?"}
  MEM -- yes --> SHOW["Show it, still answering if it was"]
  MEM -- no --> GET["GET /api/ai/conversations/:id<br/>every part re-renders: text, reasoning,<br/>tables rebuilt from their stored query"]
  GET --> SHOW
  GET -- 404 --> GONE["This chat doesn't exist, or it was deleted"]
  SHOW --> REN(["Rename"]) --> PATCH["PATCH /api/ai/conversations/:id<br/>it keeps its place in the list"]
  SHOW --> DEL(["Delete"]) --> STOP["stop its answer · DELETE /api/ai/conversations/:id<br/>the open chat → a new chat"]
  SIGNOUT(["Sign out"]) --> DROP["Stop every answer and forget the chats<br/>the next user loads their own"]
```

**Switching doesn't stop an answer.** `store/chat-store.ts` keeps each chat it has shown as an AI SDK `Chat` (up to 10; then the oldest idle ones are forgotten and load again when shown), so an answer keeps arriving while the user is in another chat or on another page.

**Titles.** A chat is saved with its first question as the title (`provisionalTitle` in `conversation-title.ts`). While the first answer streams, Claude Haiku writes a title of a few words in the question's language (one small call per new chat, whatever model answers). `onEnd` saves it with `retitle`, which only replaces that first-question title, so a chat the user renamed meanwhile keeps their name. The UI message stream runs `onEnd` before it closes, so the list's refetch at the end of the answer already gets the title. If the call fails, the question stays the title.

**Why a deleted chat stays deleted:** the save at the start of a turn creates the row (`ConversationsService.start`), and the one at its end (`finish`) only updates it. A chat deleted while it was still answering isn't brought back when its answer is saved.

**Why components come back by themselves:** a message is saved with its `parts`: text, reasoning, and each tool call with its input and output. The chat renders purely from parts, so a restored conversation looks as it did. Tables rebuild from their stored *query*, so they show current data, while the text above them says what was true then.

**Why the server owns the history:** the client sends only its new message. The conversation follows the user to any browser, requests stay small, and a client can't rewrite past tool results that Claude will read. The cost: every turn sends the whole saved conversation to Claude, so clearing a long chat also makes the next answers cheaper.

## 3. Layering: who calls whom

```mermaid
flowchart LR
  subgraph IN["Inbound adapters · siblings"]
    HTTP["UsersController<br/>JWT guard + @Roles<br/>Zod query pipe"]
    TOOL["AiTools · listUsers<br/>TOOL_ROLES → activeTools<br/>Zod tool input"]
  end
  SVC["UsersService<br/>rules · PublicUser mapping · audit on writes"]
  REPO["UsersRepository<br/>Prisma queries"]
  DB[("PostgreSQL")]
  HTTP --> SVC
  TOOL --> SVC
  SVC --> REPO --> DB
  TOOL -.->|never| HTTP
  TOOL -.->|never| REPO
```

A tool is an inbound adapter, like a controller: both translate an outside request into a call on the service layer, where the business rules live. Nest's guards and pipes don't run for tool calls, so the tool layer brings its own role map (`TOOL_ROLES`) and validation (the Zod tool input, then the same `ListUsersQuerySchema` the HTTP endpoint uses). The other tools pair up the same way, each with the controller of its page: `listAlarms` and `AlarmsController` both call `AlarmsService` through `ListAlarmsQuerySchema`, `listAuditLogs` and `AuditController` both call `AuditService` through `ListAuditLogsQuerySchema`, `showShiftCalendar` and `ShiftsController` both call `ShiftsService.calendar` through `ShiftCalendarQuerySchema`, and so on for alarm rules, the logbook, devices, tags and assets.

## 4. Forms in the chat: open, save, record

*"Create a user named Milan Milanović"*, or *"raise the threshold of wet wel hihg levl to 5"*: the answer holds the app's own form, the one its page shows in a modal, drawn in place by `InlineDialog`. It has the same header, fields, button and top-right X, pre-filled with what Claude understood. The form tools never write anything. The user checks the form and saves it through the same REST endpoint the modal uses.

```mermaid
sequenceDiagram
  actor User
  participant Chat as Browser · chat
  participant API as API
  participant Claude
  participant DB as PostgreSQL

  User->>Chat: "raise the threshold of wet wel hihg levl to 5"
  Chat->>API: POST /api/ai/chat
  Note over API: admin + components on: the prompt lists every<br/>device, tag and alarm rule with ids, plus the Forms section
  API->>Claude: prompt + history + tools
  Note over Claude: matches the words to "Wet well high level"<br/>in the rule list, typos and Serbian included
  Claude->>API: editAlarmRule { ruleId, changes: { threshold: 5 } }
  API->>API: execute: admin? ruleId on the list? → { status: opened, rule: snapshot }
  API-->>Chat: the tool part streams in, Claude adds one sentence
  Chat->>API: GET /api/alarm-definitions/:id (the rule as it is now)
  Chat->>User: Edit alarm rule form, threshold 5, hint "Was 4.5"
  User->>Chat: Save rule
  Chat->>API: PATCH /api/alarm-definitions/:id (the same request as the modal)
  API->>DB: update + audit
  Chat->>API: PUT /api/ai/conversations/:id/forms/:toolCallId { saved, entityId }
  API->>DB: lock the conversation row, add output.outcome { saved, changed: threshold 4.5 → 5 }
  API-->>Chat: the tool output with its outcome
  Chat->>User: "✓ Saved Wet well high level: threshold 4.5 → 5 · Open in new tab"
```

**Names are Claude's job, ids are the tool's input.** As with assets and people, every request lists every device (`<devices>`, `DevicesService.options()`), every tag (`<tags>`, `TagsService.options()`) and every alarm rule (`<alarm-rules>`, `AlarmDefinitionsService.options()`) with its id: the details cards that take them are offered to everyone, with components on or off, and the form tools use the same lists. The logbook forms are for everyone, and only an entry's author may edit it, so every request with components on also lists the user's own 30 latest entries (`<your-logbook-entries>`, `LogbookService.options()`), with times in their time zone. Claude matches the user's words to an entry, typos, partial names and Serbian included, and writes the id. A tag whose name other tags share says so on its line ("· same name at Harbor Pumping Station ·"): the list goes by asset, so the two "Wet well level" tags sit far apart, and Haiku took the first it read without noticing the second. If the words fit several entries equally well ("the wet well level rule"), it asks which one before calling a tool; if nothing fits, it says so (except for a new dashboard, where it leaves the choice out instead, see §5). No code matches names. `execute` rejects an id that isn't on the lists, and Claude tries again. Each list is sent only when a tool that takes it is offered (`AiTools.filterOptions`), so a user gets only their own entries, and nobody with components off gets those (the edit form is the only tool that takes them). The shift templates (`<shift-templates>`, `ShiftsService.listTemplates()`, with their plant-time hours and "switched off" for inactive ones) are in every prompt, since the shift calendar takes them as a filter for everyone. A scheduled shift has no list: there are too many, so `editShift` and `removeShift` name one by its person (from `<people>`), the plant day it starts and, when needed, its template, and `execute` looks it up exactly by those ids. A deactivated person keeps their planned shifts, which then count as unfilled, so those two tools and the shift calendar also take the deactivated people (`<former-people>`, `UsersService.formerOptions()`, sent only when there are any): "Liam left, give his shifts next week to Sofia" names Liam from there and Sofia from `<people>`.

**With components off.** A text-only answer has nowhere to show a form, so the form tools aren't offered. An admin's prompt still names the forms, by their titles (`FORM_TITLES` in `assistant.ts`), so a request for one ("add rule with condition not equal to") gets one or two sentences: turn on the **Generate UI components** switch and ask again, or use the page. Claude doesn't ask for the values, since it has nothing to put them in. Once the switch is on, the earlier request is still in the conversation, so "ask again" can be as short as "now".

**Forms of another role.** A user (not an admin) has only the logbook forms and the two for their own account (display name, password). Their prompt lists the forms their role can't open, with the role that can (`AiTools.formsFor`, from `TOOL_ROLES`). Asked to "create a new user", Claude says only admins can, instead of sending them to a page that hides the button from them.

**States of a form part** (`frontend/src/features/assistant/components/form-part-view.tsx`):

| Part | Renders |
|---|---|
| `input-streaming`, `input-available` | skeleton, "Opening the … form" |
| `output-error` (e.g. an id not on the lists, which Claude then corrects) | alert |
| `output-available`, no `outcome` | the form in `InlineDialog`. The edit form loads the rule through `GET /alarm-definitions/:id` and puts Claude's `changes` over it, each changed field hinting what it was. The button stays off while the answer that opened it is still streaming. |
| `output-available` with `outcome` | one line: "✓ Added Milan Milanović" with Open in new tab, or "closed without saving" |

**Recording the outcome.** The tool call ended when the form opened, and the save is an ordinary REST request the AI side never sees. So after a save, or the X, the browser calls `PUT /api/ai/conversations/:id/forms/:toolCallId` with `{ status: 'saved', entityId }` or `{ status: 'closed' }`. A form that saves several shifts (a weekly repeat, a copied week, a change to the rest of a series) also sends `entityIds`, so the outcome can say how many and which days. `AiFormsService.recordOutcome` writes `outcome` into that tool call's output in the saved conversation:
- **Once, for an open form, in your own conversation, for your role.** Otherwise 409, 404 or 403.
- **The facts come from the database.** The browser sends only an id. The server reads the user or rule and writes the names itself, and for an edit what changed against the snapshot taken when the form opened (`diff`). A removed shift has nothing left to read, so its outcome says what the database still holds: whether the shift is gone, and how many shifts of its series are still planned. Claude never reads browser-written text as fact.
- **No lost writes.** The conversation is one JSONB value, and the chat saves all of it when an answer ends. Both writers lock the row, and a save keeps any outcome already recorded (`keepOutcomes`), so an answer that ends after the user saved a form can't undo the outcome.

The result: a reload shows the outcome line instead of the form (no duplicate "Add user"), Claude reads on its next turn that Milan was added, and none of it costs a model call. A rule saved through a form is in the next request's `<alarm-rules>`, so "now edit it" works straight away.

## 5. Dashboards from the chat: preview, draft, save

*"A dashboard for Riverside with the open critical alarms, a 7-day chart of the reservoir level and who's on duty"*: Claude calls `createDashboard` with a name and the widgets, each with its type, size and the filters of its page. The answer previews them with the Dashboard page's own `DashboardGrid` and widgets (`mode="preview"`), and **Open in new tab** opens the page with that layout as an unsaved dashboard in edit mode. The user fills in what is missing, adjusts it and saves it. Nothing is stored before that except the tool call in the saved conversation.

```mermaid
sequenceDiagram
  actor User
  participant Chat as Browser · chat
  participant Page as Browser · Dashboard page (new tab)
  participant API as API
  participant Claude
  participant DB as PostgreSQL

  User->>Chat: "a dashboard for Riverside with ..."
  Chat->>API: POST /api/ai/chat
  API->>Claude: prompt (asset tree, tags) + history + tools
  Claude->>API: createDashboard { name, widgets[] }
  API->>API: execute: fields fit each widget's type? ids on the lists?<br/>→ { name, widgets: title, type, shows, missing }
  API-->>Chat: the call streams in, Claude says what is still missing
  API->>DB: the answer ends: save the conversation (the call is the draft)
  Chat->>API: GET /api/ai/conversations/:id/dashboard-drafts/:toolCallId
  API-->>Chat: { draft, dashboard: null } → "Not created yet"
  Chat->>User: preview: the page's grid, a widget without a tag in red
  User->>Page: Open in new tab · /dashboard?conversationId=…&toolCallId=…
  Page->>API: GET …/dashboard-drafts/:toolCallId (owner only)
  Page->>User: the draft in edit mode, Save off: "1 widget needs attention"
  User->>Page: picks the tag, Save
  Page->>API: POST /api/dashboards { name, isShared, widgets, source }
  API->>DB: dashboard + widgets + audit, source unique per draft
  Page->>User: /dashboard?board=…
  User->>Chat: back to the chat tab (window focus)
  Chat->>API: GET …/dashboard-drafts/:toolCallId
  API-->>Chat: { dashboard: { id, name } } → "Created", link to ?board=…
  Chat->>API: GET /api/dashboards/:id
  API-->>Chat: the saved dashboard → the card draws it instead of the draft
```

**The status lives on the dashboard.** Unlike a form's outcome, it isn't written into the conversation: `dashboards.source_conversation_id` + `source_tool_call_id` (unique together) record which draft a dashboard was saved from, and the chat derives *Created* from them every time it asks.
- **Delete the dashboard** and the draft reads *Not created yet* again; its link opens the draft again.
- **Once created, the card shows the dashboard, not the draft:** its name, sharing and widgets as saved (`GET /dashboards/:id`), so the widgets the user completed on the page show their views, and a later rename or edit shows too. Until it loads, and after a delete, the card draws the draft.
- **Two tabs from the same answer:** the second save is a 409 ("already created, open it").
- **An old draft link** (an old tab, the browser history) redirects to the dashboard saved from it.
- **Delete the chat** and the dashboard stays, its source cleared (`ON DELETE SET NULL`); the draft link then says the draft is no longer available.

The chat's status and saved-dashboard queries refetch when its window gets focus back, so switching back from the page's tab shows the change without a reload. Claude still knows only its draft and `created.name`, not the edits made on the page.

**Claude reads the status too.** On every turn, `DashboardDraftsService.withStatus` gives Claude's copy of the history a `created` field on each draft's output: `{ name }` or `null`. Only that copy changes; the conversation streamed and saved is the one without it. So "did I save it?" is answered from the database, not from what the browser said.

**Incomplete widgets are fine.** The user rarely names everything, so every config field is optional:
- A missing value is accepted: `execute` lists it under `missing` ("a tag"), the preview and the page show that widget with a red border and the reason instead of its view, and *Save* stays off until it is filled in.
- Claude doesn't ask before drawing it. A choice the user didn't make, or one whose words fit several tags or assets equally well (or none), is left out, and Claude names the entries that fit in its sentence after the preview. An unclear asset leaves the widget on every asset; an unclear tag or figure leaves it marked red. This overrules the prompt's pick-list rule ("ask which one the user means"), so the prompt says it in a *New dashboards* section of its own, as it does for forms: said only in the tool's description, Haiku 4.5 asked anyway.
- What Claude got wrong is rejected, and Claude tries again: a field the widget's type doesn't take, a value its page doesn't accept, a chart period that ends before it starts, or an id that isn't on the lists.
- A window ending now ("last week") is the widget's `range`, which moves along with the time. Only a chart also takes a fixed period the user names by its dates ("March 2025"), as `from` and `to`.
- The page checks the draft again when it opens it (the same `widgetIssues`, plus whether its tags and assets still exist), since one may have been deleted after the chat.

**One flat config, for a small schema.** The default model is a Haiku, and an array of nine per-type variants is a large schema to fill. So each widget's `config` is one object holding every widget type's fields, each optional and saying which types use it. `execute` checks it against the widget's own type. A compile-time check in `assistant.ts` fails if a widget type gains a field the tool doesn't have.

**Refining** ("make the chart wider", "add the logbook") is a new call with the whole layout: each call is its own preview and its own draft. Editing an existing dashboard from the chat is out of scope; Claude points to *Edit* on the Dashboard page.

## Adding the next domain

1. **Contract:** add the tool's schema to `genUiToolSchemas` in `packages/shared/src/assistant.ts`, with a `description` and a `.describe()` on every field. That text is how Claude learns the tool.
2. **Tool:** add it in `backend/src/features/ai/ai.tools.ts`, calling that domain's service, plus one `TOOL_ROLES` line. Export the service from the domain's module and import that module in `ai.module.ts`.
3. **Renderer:** add a body component in `frontend/src/features/assistant/components/tool-bodies/` that wraps the domain's existing table (or view, like the shift calendar), and an entry in `lib/tool-renderers.ts` that names it and links to its page. Keep role-based row actions inside the view itself, so the chat gets the same ones as the page. What must differ in the chat is a prop on the page's own component (`dense`, `controls={false}`, `only`), never a copy of it. A view that is a card of its own on its page sets `framed: false` and places the link it is handed. A filter the page sets with the asset or people dropdown takes the same id in the tool; Claude picks it from the lists in its prompt.

The system prompt changes only for a new pick list. TypeScript fails the build if the backend tools and the shared contract drift apart, or if a tool has no renderer.

**Adding a form tool** (create or edit something):
1. **Contract:** input and output schemas in `assistant.ts` (the input is the form's pre-fill; an edit takes the record's id from a prompt list), the output with `status: 'opened'` and an optional `outcome`, the name in `FORM_TOOL_NAMES`, and the dialog's title in `FORM_TITLES` (the chat labels the form with it, and a text-only answer names it).
2. **Tool:** `execute` checks the role and the ids and returns `opened`; it never writes. Add a `TOOL_ROLES` line, and an entry in `AiFormsService`'s `saved` map that reads the saved record. If Claude must pick a record by name, give it a pick list: an `options()` method on the service, loaded in `filterOptions` when a tool that takes it is offered, a block in `pickLists()`, and an `idChecks` entry. A list that can grow long also goes in `LOOKUP_LISTS`, with its lines in `pick-list-lines.ts`, so it can be left out and looked up. Don't match names in code.
3. **Form:** split the page's dialog into the dialog and a form component that sits inside it (`CreateUserForm`, `DefinitionForm`), so the modal is unchanged, then add a body in `components/form-bodies/` that renders that form and its `FORM_RENDERERS` entry in `lib/form-renderers.ts`.

## Where the code lives

| Step | File |
|---|---|
| Model, effort, components toggle | `frontend/src/features/assistant/store/assistant-preferences.ts` |
| Open, send, delete, auth: every chat shown in this tab | `frontend/src/features/assistant/store/chat-store.ts` |
| The list of chats: panel or sheet, search, rename, delete | `frontend/src/features/assistant/components/chat-nav.tsx`, `chat-nav-item.tsx`, `chat-nav-toggle.tsx`, `rename-chat-dialog.tsx`, `hooks/use-chat-actions.tsx`, `hooks/use-chat-nav-inline.ts`, `api/`; the panel in `frontend/src/routes/_authenticated/assistant.tsx` |
| Thread, effort picker (a model picker too with more than one model), context meter, nearly-full / full notice, toolbar, composer | `frontend/src/features/assistant/components/chat-thread.tsx`, `chat-thread-view.tsx`, `model-settings.tsx`, `context-meter.tsx`, `chat-limit-notice.tsx`; `lib/context-usage.ts` |
| Render parts, Markdown | `frontend/src/features/assistant/components/chat-message.tsx`, `message-markdown.tsx`, `message-reasoning.tsx` |
| Tool → component registry | `frontend/src/features/assistant/lib/tool-renderers.ts`, the bodies in `components/tool-bodies/`, drawn by `components/tool-part-view.tsx`; shared types in `types.ts` |
| Form tools: the form in the answer, its states, recording the outcome | `frontend/src/features/assistant/lib/form-renderers.ts`, the bodies in `components/form-bodies/`, `components/form-part-view.tsx`, `hooks/use-record-form-outcome.ts`, `frontend/src/components/inline-dialog.tsx` |
| The forms (page modal and chat) | `frontend/src/features/<feature>/components/`: `users/…/create-user-form.tsx`, `alarms/…/definition-form.tsx`, `devices/…/device-form.tsx`, `tags/…/tag-form.tsx`, `assets/…/asset-form.tsx`, `logbook/…/entry-form.tsx`, `shifts/components/dialogs/` (`schedule-shift-form.tsx`, `edit-shift-form.tsx`, `copy-week-form.tsx`, `template-form.tsx`); each next to the `x-dialog.tsx` the page uses |
| "Open in new tab" link | `frontend/src/components/view-full-page-link.tsx` |
| Details cards and sheets (page and chat) | `frontend/src/components/detail/` (`DetailSheet`, `DetailCard`, `DetailHeader`, `DetailList`, …) and `frontend/src/hooks/use-detail-selection.ts`; the details: `alarms/…/alarm-detail.tsx`, `alarms/…/definition-detail.tsx`, `devices/…/device-detail.tsx`, `tags/…/tag-detail.tsx` |
| The tables and views (page and chat) | `frontend/src/features/<feature>/components/`: `alarms/…/alarms-table.tsx`, `alarms/…/definitions-table.tsx`, `logbook/…/logbook-table.tsx`, `devices/…/devices-table.tsx`, `tags/…/tags-table.tsx`, `assets/…/assets-table.tsx`, `users/…/users-table.tsx`, `audit/…/audit-table.tsx`, `telemetry/…/telemetry-explorer.tsx`, `shifts/components/calendar/shift-calendar.tsx`, `shifts/components/on-duty/on-duty-strip.tsx` |
| Asset, people, device, tag, alarm rule, own logbook entry and shift template lists, id check | `backend/src/features/ai/ai.tools.ts` (`filterOptions`, `idChecks`); listed by `system-prompt.ts` |
| Device, tag and rule lines, and what a lookup returns | `backend/src/features/ai/pick-list-lines.ts`; the `lookup` tool in `ai.tools.ts`; hidden in the chat by `chat-message.tsx` and `lib/visible-parts.ts` |
| Recording a form's outcome | `backend/src/features/ai/ai-forms.service.ts`; `keepOutcomes` in `conversations.service.ts` |
| Dashboard drafts: the tool's summary, the draft endpoint, the status for Claude | `backend/src/features/ai/dashboard-draft-summary.ts`, `dashboard-drafts.service.ts`; `DashboardsService.createdFrom` |
| Dashboard drafts: the preview, the page that opens them | `frontend/src/features/assistant/components/tool-bodies/dashboard-draft-body.tsx`; `frontend/src/features/dashboards/` (`lib/draft.ts`, `hooks/use-widget-states.ts`, `components/dashboard-grid.tsx`) and `routes/_authenticated/dashboard.tsx` |
| Contract: models, request, tools, messages | `packages/shared/src/assistant.ts` |
| Endpoints | `backend/src/features/ai/ai.controller.ts` |
| Model call, stream, save | `backend/src/features/ai/ai.service.ts` |
| Saved conversations | `backend/src/features/ai/conversations.service.ts` |
| Chat titles | `backend/src/features/ai/conversation-title.ts` |
| Tools and role map | `backend/src/features/ai/ai.tools.ts` |
| System prompt and guardrail, its cache blocks | `backend/src/features/ai/system-prompt.ts` |
| Standing instructions (Settings page) | `backend/src/features/ai/ai-instructions.service.ts`, `ai-instructions.controller.ts` (`GET`/`PUT /api/ai/instructions`); `frontend/src/features/settings/`, `routes/_authenticated/settings.tsx` |
