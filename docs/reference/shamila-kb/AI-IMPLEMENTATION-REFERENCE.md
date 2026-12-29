# الدليل المرجعي للوكلاء الذكيين — AI-IMPLEMENTATION-REFERENCE

صُمّم هذا المستند ليكون **نقطة الدخول الموحدة (Consolidated Entry Point)** لأي وكيل ذكاء اصطناعي أو مهندس يدرس **المكتبة الشاملة** (`Shamela Library v2.0.0.0`، إصدار البيانات `جمادى الآخرة ١٤٤٨ هـ`) بهدف تخطيط الميزات أو تحسين تجربة المستخدم أو بناء قدرات مماثلة في **مكتبة الكبير (Maktabatul Kabeer)**.

---

## 1. القيود المعرفية وحدود الدليل (Boundary Contract)

- **قائم على الملاحظة السلوكية الصرفة:** جميع التوصيفات، التسميات العربية الحرفية، الاختصارات، تدفقات الشاشات، وأسماء كائنات الواجهة (`QMenu`, `DisplayBook`, `ContinuousTextView`, `Takreej`, `Man`, `ManList`, `TorqList`, `QuranWidget`, `SearchWindow`, `WidgetResults`, `SelectBook`, `ControlWindow`, `Saved`, `OptionsWindow`, `AiSearchWidget`) مستخلصة حصرًا من التفاعل الحي مع الواجهة وشجرة الإتاحة (UIA) واللقطات الأصلية.
- **لا ادعاء بالهندسة الداخلية:** لا تتضمن هذه الحزمة أي تفاصيل عن الشيفرة المصدرية أو خوارزميات الفهرسة أو هياكل قواعد البيانات.

---

## 2. خريطة التنقل السريع داخل قاعدة المعرفة

| عند البحث عن... | انتقل مباشرة إلى... | الملفات المساندة |
|---|---|---|
| نظرة معمارية على النافذة وبيئة التشغيل | [APPLICATION-OVERVIEW.md](APPLICATION-OVERVIEW.md) | `SCR-030..033` |
| جرد كل زر وقائمة وقائمة فرعية وسياق بالاسم العربي الحرفي | [MENU-INVENTORY.md](MENU-INVENTORY.md) & [UI-COMPONENT-INVENTORY.md](UI-COMPONENT-INVENTORY.md) | `SCR-003..009`, `SCR-034..052`, `SCR-100` |
| الفهرس الكامل للميزات الـ 61 ومعرفاتها الثابتة | [FEATURE-CATALOG.md](FEATURE-CATALOG.md) & [metadata/feature-index.csv](metadata/feature-index.csv) | — |
| كيف يعمل القارئ والمصورات والمصحف والتفسير وخدمات الحديث | [READER-DEEP-DIVE.md](READER-DEEP-DIVE.md) | `SCR-053..078` |
| كيف يعمل البحث السريع والشامل والمنطقي والصرفي والنتائج | [SEARCH-BEHAVIOR.md](SEARCH-BEHAVIOR.md) | `SCR-077`, `SCR-079..088` |
| تأثير كل إعداد من صفحات الخيارات الـ 11 على القراءة والبحث | [SETTINGS-IMPACT-MAP.md](SETTINGS-IMPACT-MAP.md) & [DATA-PERSISTENCE.md](DATA-PERSISTENCE.md) | `SCR-089..099` |
| مسارات المستخدم ورحلات العمل ومخططات Mermaid | [USER-WORKFLOWS.md](USER-WORKFLOWS.md), [NAVIGATION-MAP.md](NAVIGATION-MAP.md), [FEATURE-RELATIONSHIPS.md](FEATURE-RELATIONSHIPS.md) | `diagrams/` |
| حالات الفشل والانقطاع والاختبار والتغطية الفعلية | [ERRORS-AND-EDGE-CASES.md](ERRORS-AND-EDGE-CASES.md), [FEATURE-TEST-CASES.md](FEATURE-TEST-CASES.md), [AUDIT-COVERAGE-REPORT.md](AUDIT-COVERAGE-REPORT.md) | `SCR-015..018` |
| تحسينات UX والاختصارات وإتاحة قارئات الشاشة | [UX-AND-ACCESSIBILITY.md](UX-AND-ACCESSIBILITY.md) & [KEYBOARD-MOUSE-MATRIX.md](KEYBOARD-MOUSE-MATRIX.md) | — |

---

## 3. خلاصة الأنماط التصميمية الفارقة في المكتبة الشاملة (للاستلهام الهندسي)

1. **الاستعاضة عن شريط القوائم بشريط إطلاقي موحد + فضاء ألسنة قابل للتقسيم (`MainToolbarButton` + `PaneTabBar`):**
   - يُغني هذا التصميم عن التداخل العميق في قوائم `ملف/عرض`، مع توفير مرونة عالية في استضافة القراءات، البحث، المراجع، القرآن، والمذكرات داخل ألسنة قابلة للتقسيم الرأسي والأفقي (`WIN-002`) أو الترحيل لنافذة مستقلة (`Ctrl+N`).
2. **ترقية المعاينة والخدمات العلمية من «لوحة مضمنة» إلى «تبويب مستقل» (`Promote to Tab` Pattern):**
   - سمة متكررة في كل مكان: نتائج البحث (`Ctrl+D` من المعاينة)، التخريج (`عرض التخريج في تبويب مستقل`)، التراجم (`عرض الترجمة في تبويب مستقل`)، وشجرة الأسانيد (`عرض الشجرة في تبويب مستقل`). هذا يمنح الباحث معاينة فورية دون فقدان السياق، ثم استقلالية كاملة عند التعمق.
3. **قوائم السياق الهجينة (`QWidgetAction` Inside Context Menus):**
   - دمج أشرطة أزرار صغيرة (`تفصيلي | إجمالي | مشابهة | الذكاء`) ودوائر ألوان التظليل الأربع مباشرةً داخل قائمة النقر الأيمن (`SCR-005`) يختصر عدة نقرات في مكان واحد.
4. **بناء قالب العزو القابل للسحب والإفلات (`BuilderCanvas` في `SET-003`):**
   - منح الباحث تركيب صيغة التوثيق برموز منفصلة مع معاينة لحظية بدل قيود النصوص الثابتة، وهو عنصر جوهري لأي مكتبة بحثية شرعية.
5. **ثلاثية خدمات الحديث المترابطة (`Takreej` + `Man` + `TorqList`):**
   - الربط الثلاثي بين التخريج بالمتون، وتراجم الرواة السياقية عبر النقر المباشر على الاسم الأزرق في السند، وشجرة الأسانيد التفاعلية يمثل أعلى قيمة مضافة لكتب السنة.
6. **تدارك ثغرات المرصود عند التصميم الجديد (انظر [UX-AND-ACCESSIBILITY.md](UX-AND-ACCESSIBILITY.md)):**
   - توحيد اتجاه `F5`/`F6` بين قارئ الكتب والمصحف (معكوسان حاليًا).
   - حماية `Esc` من الإغلاق العرضي الفوري لتبويبات القراءة المفتوحة أو تخصيص `Ctrl+W` للإغلاق.
   - تزويد جميع أزرار الأيقونات بأسماء إتاحة (`AccessibleName`) صريحة في شجرة UIA لدعم قارئات الشاشة بالكامل.

---

## 4. التحقق الآلي السريع للوكيل عند استخدام الحزمة

قبل الاعتماد على أي رقم أو اسم أو لقطة، يمكن للوكيل الرجوع مباشرةً إلى الملفات المصدرية المهيكلة في الحزمة:
- [`metadata/feature-index.csv`](metadata/feature-index.csv) (`Feature ID` -> `Primary Document` -> `Screenshot IDs`)
- [`metadata/screenshot-manifest.csv`](metadata/screenshot-manifest.csv) (`SCR-###` -> مسار نسبي مؤكد الوجود)
- [`metadata/audit-statistics.json`](metadata/audit-statistics.json) (الأرقام الرسمية المجمعة وحالة التحقق)
- [`metadata/SHA256SUMS.txt`](metadata/SHA256SUMS.txt) (التحقق من سلامة عدم التعديل على الحزمة)
