# جرد القوائم والقوائم الفرعية والسياقية — MENU-INVENTORY

لا يستخدم التطبيق شريط قوائم علويًا تقليديًا (`MenuBar` باستثناء أيقونة النظام)، بل يعتمد على أزرار الشريط الرئيسي التي تفتح نوافذ أو قوائم منبثقة (`QMenu`)، إضافة إلى قوائم منسدلة ومسننة وقوائم سياق غنية بعناصر تفاعلية مدمجة (`QWidgetAction`).

---

## 1. قائمة النظام القياسية (`System Menu`) — `Alt+Space`

- **المصدر:** أيقونة النافذة أعلى اليمين/اليسار أو الاختصار `Alt+Space` (كائن `#32768`).
- **اللقطة:** [01-system-menu.png](screenshots/menus/01-system-menu.png) (`SCR-034`).

| الترتيب | التسمية الأصلية | النوع | الحالة عند التكبير | الاختصار | الحالة التحققية |
|---|---|---|---|---|---|
| 1 | `Restore` | Action | مفعل | — | `Verified` |
| 2 | `Move` | Action | معطل | — | `Verified` |
| 3 | `Size` | Action | معطل | — | `Verified` |
| 4 | `Minimize` | Action | مفعل | — | `Verified` |
| 5 | `Maximize` | Action | معطل | — | `Verified` |
| — | `separator` | Separator | — | — | `Verified` |
| 6 | `Close` | Action | مفعل | `Alt+F4` | `Verified` |

---

## 2. قائمة زاوية التبويبات المفتوحة (`▼`) — `Alt+T`

- **المصدر:** الزر `▼` (`ThemedCornerWidget`) أقصى يسار شريط التبويبات، أو الاختصار `Alt+T`، التلميح: `التبويبات المفتوحة Alt T`.
- **اللقطة:** [02-tab-corner-menu.png](screenshots/menus/02-tab-corner-menu.png) (`SCR-035`).
- **العناصر الملحوظة:** يعرض رأس القائمة نصًا معلوماتيًا بعدد التبويبات مثل `"التبويبات المفتوحة: ٣"`، يليه فاصل ثم عنصر لكل تبويب مفتوح ينقلك عند نقره إلى ذلك التبويب فورًا. (`Verified`)

---

## 3. قائمة نمط البحث السريع (`UpdateToolbar`)

- **المصدر:** زر السهم المنسدل الصغير بجانب خانة البحث السريع أعلى اليسار (`QToolButton` عند `rect=(42,39,60,56)`).
- **اللقطة:** [03-quick-search-scope-menu.png](screenshots/menus/03-quick-search-scope-menu.png) (`SCR-036`).

| التسمية الأصلية | النوع | الحالة الافتراضية | الاختصار | الوصف السلوكي | الحالة التحققية |
|---|---|---|---|---|---|
| `بحث إجمالي` | Radio/Check Action | `Off` | — | بحث فهرسي سريع يعرض أول 1000 نتيجة قابل لتحميل المزيد | `Verified` |
| `separator` | Separator | — | — | فاصل بين الإجمالي والتفصيلي | `Verified` |
| `بحث تفصيلي بالعبارة كاملة` | Radio/Check Action | `On` | — | مطابقة العبارة كاملة (ينعكس في التلميح: `نوع البحث: بحث تفصيلي بالعبارة كاملة`) | `Verified` |
| `بحث تفصيلي بكل الكلمات` | Radio/Check Action | `Off` | — | اشتراط وجود جميع كلمات البحث في الموضع | `Verified` |
| `بحث تفصيلي بأي من الكلمات` | Radio/Check Action | `Off` | — | مطابقة أي كلمة من كلمات الاستعلام | `Verified` |

---

## 4. قائمة «النوافذ» (`MainToolbarButton` -> `النوافذ`)

- **اللقطات:** [08-btn-nawafidh.png](screenshots/menus/08-btn-nawafidh.png) (`SCR-040`), [08b-btn-nawafidh-multitab.png](screenshots/menus/08b-btn-nawafidh-multitab.png) (`SCR-039`), [08c-btn-nawafidh-split.png](screenshots/menus/08c-btn-nawafidh-split.png) (`SCR-041`).

| التسمية الأصلية | النوع | الاختصار | التفعيل مع تبويب واحد | التفعيل مع تعدد التبويبات/التقسيم | الحالة التحققية |
|---|---|---|---|---|---|
| `نافذة جديدة` | Action | `Ctrl+N` | مفعل | مفعل | `Verified` |
| `مساحتان رأسيا` | Action/Toggle | — | معطل | مفعل عند وجود تبويبين+ (`SCR-039`) | `Verified` |
| `مساحتان أفقيا` | Action/Toggle | — | معطل | مفعل عند وجود تبويبين+ (`SCR-039`) | `Verified` |
| `مساحة واحدة` | Action | — | معطل | مفعل أثناء التقسيم فقط (`SCR-041`) | `Verified` |
| `نقل للقسم الآخر` | Action | — | معطل | مفعل عند التقسيم (`SCR-041`) | `Verified` |
| `نقل إلى نافذة جديدة` | Action | — | مفعل | مفعل | `Verified` |
| `إغلاق التبويب الحالي` | Action | `Esc` | مفعل | مفعل | `Verified` |
| `إغلاق جميع التبويبات` | Action | `Shift Esc` | مفعل | مفعل | `Verified` |
| `إغلاق التبويبات الأخرى` | Action | — | معطل | مفعل عند وجود تبويبين+ | `Verified` |

---

## 5. قوائم الترس («البحث في») والقوائم المنسدلة الفرعية

### 5.1 قائمة الترس في «اختيار كتاب» (`F10`) و«لوحة التحكم» (`F2`)
- **اللقطات:** [18-selectbook-gear-menu.png](screenshots/menus/18-selectbook-gear-menu.png) (`SCR-050`), [19-controlpanel-gear-menu.png](screenshots/menus/19-controlpanel-gear-menu.png) (`SCR-051`).
- **البنية:** رأس عنصر واجهة مدمج (`QWidgetAction`: `البحث في`) يليه فاصل ثم 3 خيارات انتقاء حصرية:
  1. `اسم الكتاب` (`Off`) — `Verified`
  2. `اسم الكتاب واسم المؤلف` (`On` افتراضيًا) — `Verified`
  3. `اسم الكتاب واسم المؤلف والبطاقة` (`Off`) — `Verified`

### 5.2 القائمة المنسدلة لخط القرآن الكريم (`القرآن` `Ctrl+Q`)
- **اللقطة:** [20-quran-font-dropdown.png](screenshots/menus/20-quran-font-dropdown.png) (`SCR-052`).
- **الخيارات:** `خط المجمع`، `الخط الأميري`، `الرسم الإملائي`. (`Verified`)

---

## 6. قوائم السياق (`Context Menus`) والقوائم الفرعية المتداخلة (`Submenus`)

### 6.1 قائمة سياق رأس التبويب (`Tab Context Menu`)
- **اللقطة:** [01-tab-context-menu.png](screenshots/context-menus/01-tab-context-menu.png) (`SCR-003`).
- **العناصر بالترتيب:** `تثبيت التبويب` (Toggle)، فاصل، `إغلاق`، `إغلاق التبويبات الأخرى` (معطل في حال تبويب وحيد)، `إغلاق جميع التبويبات`، فاصل، `نقل للقسم الآخر`، `نقل إلى نافذة جديدة`، فاصل، `تغيير عدد الكلمات في رأس التبويب` (يفتح `الخيارات -> إعدادات أخرى` محيطًا حقل `الحد الأقصى للكلمات في رأس التبويب` بإطار أحمر تنبيهي وفق [06-tab-word-count-dialog.png](screenshots/dialogs/06-tab-word-count-dialog.png)). (`Verified`)

### 6.2 قائمة سياق قارئ الكتب والمصحف (`Reader & Quran Context Menu`)
- **اللقطات:** [02-reader-context-menu.png](screenshots/context-menus/02-reader-context-menu.png) (`SCR-004`)، [03-reader-selection-context-menu.png](screenshots/context-menus/03-reader-selection-context-menu.png) (`SCR-005`)، [05-quran-context-menu.png](screenshots/context-menus/05-quran-context-menu.png) (`SCR-007`).

| العنصر / المجموعة | بدون تحديد (`SCR-004`) | مع تحديد نص (`SCR-005`) | داخل المصحف (`SCR-007`) | الحالة التحققية |
|---|---|---|---|---|
| `نسخ` | مفعل | مفعل | مفعل | `Verified` |
| `نسخ بالرسم الإملائي` | غير متاح | غير متاح | يظهر ومفعل | `Verified` |
| `نسخ مع العزو` | مفعل | مفعل | مفعل | `Verified` |
| `اختيار الكل` | مفعل | مفعل | مفعل | `Verified` |
| `بحث في جوجل` | معطل | **مفعل** | حسب التحديد | `Verified` |
| شريط `بحث في الشاملة` (`تفصيلي \| إجمالي \| مشابهة \| الذكاء`) | معطل | **مفعل** | حسب التحديد | `Verified` |
| صف دوائر `تظليل` (أصفر، أخضر، أزرق، وردي) | مخفي/معطل | **يظهر (4 دوائر لونية)** | — | `Verified` |
| `تعليق…` | مفعل | مفعل | — | `Verified` |

### 6.3 قائمة سياق محرر «مذكرات» ومحادثات «الذكاء»
- **محرر المذكرات ([07-mudhakirat-editor-context.png](screenshots/context-menus/07-mudhakirat-editor-context.png), `SCR-008`):** تضم 7 أوامر تحرير قياسية: `تراجع Ctrl+Z`، `إعادة Ctrl+Y`، `قص Ctrl+X`، `نسخ Ctrl+C`، `لصق Ctrl+V`، `حذف`، و`اختيار الكل Ctrl+A`. (`Verified`)
- **قائمة محادثات الذكاء الاصطناعي ([04-ai-conversation-context.png](screenshots/context-menus/04-ai-conversation-context.png), `SCR-006`):** `إعادة تسمية`، `تثبيت`، `حذف` (حُفظت دون تنفيذ الحذف). (`Verified`)

### 6.4 قائمة سياق الجلسات + القائمة الفرعية المتداخلة (`Submenu`)
- **المصدر:** نافذة `المحفوظات` (`Ctrl+L`) -> تبويب `جلسات العمل السابقة` -> النقر بالزر الأيمن على جلسة.
- **اللقطات:** [08-sessions-context-menu.png](screenshots/context-menus/08-sessions-context-menu.png) (`SCR-009`), [01-sessions-open-single-tab-submenu.png](screenshots/submenus/01-sessions-open-single-tab-submenu.png) (`SCR-100`).
- **البنية:**
  - `فتح جلسة العمل`
  - `فتح جلسة العمل في نافذة منفصلة`
  - **`فتح تبويب واحد من جلسة العمل` ► (قائمة فرعية متداخلة Submenu `Verified`)** — تتفرع ديناميكيًا لتسرد كل تبويب محفوظ في تلك الجلسة مثل `[تقييدات, مذكرات, بحث إجمالي: الزكاة]`.

---

## 7. ملخص التغطية الإحصائي للقوائم

- **أزرار الإطلاق الرئيسية العليا:** `13` زرًا في الشريط الرئيسي + `2` زر/شارة في شريط البحث السريع + `1` زر زاوية + `1` قائمة نظام = `17` نقطة دخول رئيسية موثقة.
- **القوائم المنسدلة وقوائم السياق الحقيقية:** `11` قائمة رئيسية/سياقية + `1` قائمة فرعية متداخلة ديناميكية (`فتح تبويب واحد من جلسة العمل`) موثقة بالكامل في اللقطات ومخرجات UIA.
