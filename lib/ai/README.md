# AI Multimodal Bookkeeping · Code Guide

> Single Entry Point:`AiBookkeeper.fromText / fromImage / fromAudio`
> Single Data Model:`BillInfo`
> Three-Tier Architecture:**Channel Entry** → **Application Layer** → **Base Core**

5 input channels (Chat/Album/Camera/Voice/Auto-Screenshot/Auto-Notification Text) share the same processing pipeline.
This document helps you **figure out which file to modify within 3 minutes**.

---

## 1. Three-Tier Architecture

```
┌─────────────────────────────────────────────────────────────────────┐
│ Layer 3 · Channel Entry                                              │
│                                                                      │
│  ai_chat_page          uses ai_chat_service ─┐                       │
│  image_billing_helper                        │                       │
│  voice_billing_helper                        │  Calls                │
│  auto_billing_service                        ▼                       │
└────────────────────────────────────────────┬─────────────────────────┘
                                             │
┌────────────────────────────────────────────▼─────────────────────────┐
│ Layer 2 · AiBookkeeper (services/ai/ai_bookkeeper.dart)              │
│                                                                      │
│  fromText / fromImage / fromAudio                                    │
│   ↓ 1. AiExtractionContext.forLedger     (Query categories + accounts + custom template) │
│   ↓ 2. AiExtractionEngine.extractFromX   (Get List<BillInfo>)        │
│   ↓ 3. BillCreationService.createFromBill(Store each record + match category/account/tags) │
│   ↓ 4. Aggregate and return BookkeepingResult (savedBills/txIds/failedCount) │
└────────────────────────────────────────────┬─────────────────────────┘
                                             │ Calls
┌────────────────────────────────────────────▼─────────────────────────┐
│ Layer 1 · AI Base Core (ai/core/) - No business dependencies         │
│                                                                      │
│  AiExtractionEngine.extractFromText/Image/Audio                      │
│   ↓ PromptBuilder.build       (Assemble prompt, inject categories/accounts/time) │
│   ↓ AIProviderFactory.chat/vision/speechToText  (Call provider APIs) │
│   ↓ JsonResponseParser.parse  (JSON5 fault tolerance, sanitize fallback) │
│   ↓ List<BillInfo>            (amount validated, time fallen back)   │
└──────────────────────────────────────────────────────────────────────┘
```

**Mandatory Dependency Direction (Unidirectional)**: L3 → L2 → L1, never reverse.
**Communication between L1 / L2 uses pure data `AiExtractionContext` + `BillInfo`, with no Riverpod / Repository reverse coupling**.

---

## 2. File Manifest

### Layer 1 · Base Core (`lib/ai/`)

| File | Responsibility | When to Modify |
|---|---|---|
| `core/bill_info.dart` | `BillInfo` + `BillType` data models | Adding fields, adjusting JSON compatibility |
| `core/ai_extraction_context.dart` | Context DTO + `forLedger` factory | Modifying user context passed to AI |
| `core/prompt_builder.dart` | Prompt assembly (default template + placeholder replacement) | Adjusting prompt text |
| `core/json_response_parser.dart` | JSON parsing, JSON5 fault tolerance, `_sanitize` validation | AI occasionally returns new strange formats |
| `core/ai_extraction_engine.dart` | Abstraction + `DefaultAiExtractionEngine` | Adding new modalities (e.g., video) or changing provider integration |
| `providers/ai_provider_factory.dart` | Provider SDK factory (chat/vision/speech) | Adding new providers, adjusting timeouts |
| `providers/ai_provider_manager.dart` | Provider configuration storage (SharedPrefs) | Changing config storage format |
| `providers/ai_provider_config.dart` | Provider configuration model | Adding new config fields |
| `providers/ai_constants.dart` | SharedPrefs key constants | Adding new local storage keys |

### Layer 2 · Application Layer (`lib/services/ai/`)

| File | Responsibility | When to Modify |
|---|---|---|
| `ai_bookkeeper.dart` | **Sole external entry point**, called by all 5 channels | Adding new channels, adjusting pre/post-storage processing |
| `bookkeeping_result.dart` | Unified result model | Adding summary fields (e.g., total amount) |
| `ai_chat_service.dart` | Conversation orchestration (intent determination + free chat) | Adjusting chat intent judgment, free chat prompt |
| `ai_quick_command_service.dart` | Quick command templates | Adding new quick commands |

### Layer 2 · Storage (`lib/services/billing/`)

| File | Responsibility | When to Modify |
|---|---|---|
| `bill_creation_service.dart` | `BillInfo` → `transactions` table + category/account/tag matching | Modifying matching logic, type inference |
| `category_matcher.dart` | Keyword dictionary → Category ID | Adjusting dictionary |
| `post_processor.dart` | Refresh statistics after storage + trigger sync | Adjusting post-processing timing |

### Layer 3 · Channel Entry

| File | Channel | When to Modify |
|---|---|---|
| `lib/pages/ai/ai_chat_page.dart` | AI Chat UI + multi-record cards | Modifying chat page UI / card interaction |
| `lib/services/ai/ai_chat_service.dart` | Conversation orchestration | Already in Layer 2 (handles dual roles) |
| `lib/utils/image_billing_helper.dart` | Album/Camera | Modifying image bookkeeping flow / toast copy |
| `lib/utils/voice_billing_helper.dart` | Voice recording | Modifying recording UI / silence detection |
| `lib/services/automation/auto_billing_service.dart` | Background monitoring (screenshots + notification text) | Modifying file waiting / notification format |

---

## 3. Five-Channel Sequence

### 3.1 AI Chat (Text)

```
User input → ai_chat_page._sendMessageText
              ↓
            chatService.processMessage  (Intent determination)
              ↓ Is transaction intent
            chatService._handleTransaction
              ↓
            bookkeeper.fromText(text, ledgerId, billingTypes=['ai'])
              ↓
            (Layer 2 three steps: context → engine.extractFromText → createFromBill per record)
              ↓
            AIResponse.billCards(bills, txIds)
              ↓
            ai_chat_page renders multiple records into N BillCardWidgets
```

### 3.2 Album/Camera

```
User selects image → image_billing_helper.pickImageForBilling
              ↓ AI vision config check + get current ledger
            bookkeeper.fromImage(image, ledgerId, billingTypes=['image','ai'],
                                 onSaved: attachmentService.saveAttachment)
              ↓
            (Layer 2 three steps; onSaved attaches image to each record)
              ↓
            PostProcessor.run + toast "Success × N"
```

### 3.3 Voice Recording

```
User holds microphone → voice_billing_helper records + silence detection
              ↓ Stop recording
            bookkeeper.fromAudio(audio, ledgerId, billingTypes=['voice','ai'])
              ↓ (Internal STT first → text flows through fromText pipeline)
              Returns ({result, recognizedText})
              ↓
            UI immediately displays recognizedText to user
              ↓ + PostProcessor.run + toast
```

### 3.4 Auto-Screenshot (Background Monitoring)

```
ScreenshotMonitorService detects new screenshot
              ↓
            auto_billing_service.processScreenshot
              ↓ File ready + deduplication + AI vision config check
            bookkeeper.fromImage(...)  ← Same as 3.2
              ↓
            Notification center displays "✅ Auto bookkeeping successful"
```

### 3.5 Auto-Notification Text (Quick Commands)

```
iOS Quick Commands / Android Notification Listener → text payload
              ↓
            auto_billing_service.processText
              ↓ AI text config check
            bookkeeper.fromText(...)  ← Same as 3.1
              ↓
            Notification center displays
```

---

## 4. "I Want to Modify X, Which File Should I Modify?"

| I Want to Modify… | Modify This File |
|---|---|
| AI prompt template | `lib/ai/core/prompt_builder.dart` `defaultTemplate` |
| Prompt placeholders (e.g., adding `{{LEDGER_NAME}}`) | `prompt_builder.dart` + `ai_extraction_context.dart` |
| JSON parsing fault tolerance for AI response (new format exceptions) | `lib/ai/core/json_response_parser.dart` |
| amount/time validation rules | `json_response_parser.dart` `_sanitize` |
| BillInfo fields (adding currency, etc.) | `lib/ai/core/bill_info.dart` |
| AI provider integration | `lib/ai/providers/ai_provider_factory.dart` |
| AI request timeout | `ai_provider_factory.dart` `_getDio` |
| Category matching algorithm | `lib/services/billing/category_matcher.dart` + `bill_creation_service.dart` `_matchCategory` |
| Account matching algorithm | `bill_creation_service.dart` `_matchAccountByName` |
| Automatic tag attachment after storage | `bill_creation_service.dart` `_addTags` |
| Conversation intent determination | `ai_chat_service.dart` `_isTransactionIntent` |
| Multi-record card UI | `ai_chat_page.dart` `_buildMultiBillBubble` |
| Single record card UI | `lib/widgets/ai/bill_card_widget.dart` |
| Undo/Edit/Switch Ledger | `ai_chat_page.dart` `_handleUndoOne / _handleEdit / _handleChangeLedger` |
| Image attachment method (all records / first record) | `image_billing_helper.dart` `onSaved` callback |
| Background monitoring notification copy | `auto_billing_service.dart` `_successTitle / _successBody` |

---

## 5. 关键决策

### 5.1 为什么 `AiExtractionEngine` 接受 `AiExtractionContext` 而不是 `Repository`?

底座要可以**独立单测、独立 package**,不该依赖 Drift / Riverpod / SharedPrefs。
`AiExtractionContext.forLedger(repo, ledgerId)` 是 Layer 2 把所有上下文一次性查好,
塞成 value object 喂给 Layer 1。

### 5.2 为什么 5 个渠道不直接调 `BillExtractionService`,要走 `AiBookkeeper`?

直接调底座只能拿到 `List<BillInfo>`,还要自己:
- 逐笔调 `BillCreationService.createFromBill`
- 处理单笔失败不影响其他笔
- 回填实际入库的分类/账户名(给 UI 卡片显示)
- 聚合统计(成功 N 笔、合计金额)

这些样板代码以前每个渠道都写一遍,改一处漏一处。
现在 `AiBookkeeper._persistAll` 一处实现,5 渠道复用。

### 5.3 Why does `JsonResponseParser._sanitize` fall back missing time to `DateTime.now()`?

AI occasionally outputs unparseable timestamps (`"2222 - 2 2 - 2T18:08:00"`). If this record were discarded,
the user explicitly entered "groceries 30" but was told it failed, leading to a poor user experience.
amount is a hard requirement (discard if missing); time is a soft fallback, recorded at the current time.

### 5.4 Why was `BillCreationService.createBillTransaction(OcrResult)` deleted?

`OcrResult` is a legacy model from the OCR era, with fields largely overlapping with `BillInfo`.
After refactoring, all AI channels use `BillInfo`, and `OcrResult` has no callers.
Kept the only public API `createFromBill(BillInfo)`.

### 5.5 Why do image attachments attach to every record when there are multiple?

Previous design was "attach only to the first record" to save storage. However, users expect to trace back to the original image from any record (when checking bills
without needing to "find the sibling record first"), so it was changed to attach to every record. The cost is a few hundred KB × N duplication, which is acceptable.

---

## 6. Testing

| Test File | Coverage |
|---|---|
| `test/ai/core/prompt_builder_test.dart` | Prompt placeholder replacement / custom template / fallback |
| `test/ai/core/json_response_parser_test.dart` | Array / single object / Markdown / trailing comma / sanitize |
| `test/ai/core/bill_info_test.dart` | fromJson field compatibility / copyWith / time strip |
| `test/ai/core/ai_extraction_context_test.dart` | forLedger real DB integration / currency filtering |
| `test/services/ai/ai_bookkeeper_test.dart` | Single / multiple / failure / ledgerId injection / recognizedText |

Run all: `flutter test test/ai/ test/services/ai/`

---

## 7. Common Debugging Tips

### 7.1 View the prompt actually received by AI

`logger.debug('AiExtraction', 'Full prompt:\n$prompt')` — Visible in the console in debug mode.
Search for the "`AiExtraction`" tag.

### 7.2 View the raw AI response

`logger.debug('JsonResponseParser', 'Raw response: $response')` — Same as above.
Search for the "`JsonResponseParser`" tag.

### 7.3 View category/account actually matched during storage

`logger.info('BillCreation', '[自动记账] 成功 | ID:X | ...')` lists full fields.

### 7.4 Reasoning models (DeepSeek-R1 / o1) timeout

`receiveTimeout` defaults to 60s. Reasoning model inference often takes 60-180s, causing connection drops.
Solution: Switch to non-reasoning models (GLM-4-Flash / DeepSeek-V3 / Qwen-Turbo),
which match R1 accuracy on structured extraction tasks while responding in 1-3 seconds.

