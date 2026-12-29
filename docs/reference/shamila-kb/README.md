# قاعدة المعرفة لسطح المكتب — المكتبة الشاملة (Maktaba Shamila AI Knowledge Base)

توثيق منهجي وشامل مبني على الملاحظة السلوكية المباشرة لواجهة المستخدم الرسومية (GUI) لتطبيق سطح المكتب **المكتبة الشاملة** (`Shamela Library v2.0.0.0`، إصدار البيانات المشاهد: `جمادى الآخرة ١٤٤٨ هـ`)، أُعد ليكون مرجعًا متكاملًا للوكلاء البرمجيّين والمهندسين لفهم الميزات والتدفقات والعناصر التفاعلية دون الاطلاع على الشيفرة المصدرية أو ملفات القواعد الداخلية.

---

## ملخص الحزمة والنطاق

- **عدد اللقطات الموثقة:** `100` لقطة شاشة حية أصلية في [`screenshots/`](screenshots/) ومفهرسة في [`metadata/screenshot-manifest.csv`](metadata/screenshot-manifest.csv).
- **عدد الميزات المكتشفة:** `61` ميزة فريدة (`LIB-*`, `READ-*`, `HAD-*`, `QRN-*`, `SRCH-*`, `ANNOT-*`, `AI-*`, `WIN-*`, `SET-*`, `SYS-*`) في [`metadata/feature-index.csv`](metadata/feature-index.csv).
- **الرسوم التخطيطية:** `6` مخططات Mermaid مستقلة تحت [`diagrams/`](diagrams/) بالإضافة إلى مخططات مضمنة.
- **نطاق السلامة والحياد:** تم الالتزام بالاستكشاف القرائي فقط، مع عدم تعديل الكتب أو الإعدادات أو التقييدات أو المذكرات، وتصنيف كل عنصر بدقة (`Verified`, `Inferred`, `Not Verified`, `Not Available`).

---

## فهرس الوثائق الإلزامية (21 وثيقة)

| # | الملف | الوصف |
|---|---|---|
| 1 | [README.md](README.md) | دليل الدخول والبنية العامة للحزمة |
| 2 | [APPLICATION-OVERVIEW.md](APPLICATION-OVERVIEW.md) | تعريف التطبيق وبيئة التشغيل والهيكل المعماري للواجهة |
| 3 | [MENU-INVENTORY.md](MENU-INVENTORY.md) | جرد كامل للقوائم المنسدلة وقوائم السياق والأدوات والقوائم الفرعية المتداخلة |
| 4 | [FEATURE-CATALOG.md](FEATURE-CATALOG.md) | الدليل التفصيلي لجميع الميزات الـ 61 ومعرفاتها ونقاط دخولها |
| 5 | [UI-COMPONENT-INVENTORY.md](UI-COMPONENT-INVENTORY.md) | جرد عناصر الواجهة الرسومية والأزرار والأشرطة والتلميحات الحية |
| 6 | [INTERACTION-BEHAVIOR.md](INTERACTION-BEHAVIOR.md) | أنماط التفاعل والنقر والتحديد والتحويم وإعادة الحجم |
| 7 | [USER-WORKFLOWS.md](USER-WORKFLOWS.md) | رحلات المستخدم الكاملة من البداية للنهاية مع مخططات التدفق |
| 8 | [NAVIGATION-MAP.md](NAVIGATION-MAP.md) | خريطة التنقل والانتقال بين الشاشات والحالات |
| 9 | [FEATURE-RELATIONSHIPS.md](FEATURE-RELATIONSHIPS.md) | خريطة الترابط والاعتماديات المتبادلة بين الميزات |
| 10 | [READER-DEEP-DIVE.md](READER-DEEP-DIVE.md) | دراسة معمقة لقارئ الكتب والمصحف والتفسير وخدمات الحديث والمصورات |
| 11 | [SEARCH-BEHAVIOR.md](SEARCH-BEHAVIOR.md) | آلية عمل البحث السريع والشامل والمنطقي والصرفي وقياسات الأداء |
| 12 | [DATA-PERSISTENCE.md](DATA-PERSISTENCE.md) | سلوك استمرارية البيانات والمواضع والجلسات وبيانات التصدير الملحوظة |
| 13 | [SETTINGS-IMPACT-MAP.md](SETTINGS-IMPACT-MAP.md) | جرد صفحات الخيارات الـ 11 وتأثير كل إعداد على الواجهة |
| 14 | [ERRORS-AND-EDGE-CASES.md](ERRORS-AND-EDGE-CASES.md) | حالات الخطأ والحواف الفارغة والتحديث المنقطع والتحميل |
| 15 | [UX-AND-ACCESSIBILITY.md](UX-AND-ACCESSIBILITY.md) | تجربة المستخدم ودعم RTL والتنقل والخطوط والمقروئية |
| 16 | [KEYBOARD-MOUSE-MATRIX.md](KEYBOARD-MOUSE-MATRIX.md) | مصفوفة اختصارات لوحة المفاتيح والفأرة حسب السياق |
| 17 | [USER-SCENARIOS.md](USER-SCENARIOS.md) | سيناريوهات بحثية وقرائية وتطبيقية شاملة |
| 18 | [FEATURE-TEST-CASES.md](FEATURE-TEST-CASES.md) | مستودع حالات الاختبار القابلة للتكرار ونتائج التحقق الفعلية |
| 19 | [LIMITATIONS-AND-UNKNOWN.md](LIMITATIONS-AND-UNKNOWN.md) | حدود التغطية والميزات المحجوبة أو غير المتحقق منها أمانًا |
| 20 | [AUDIT-COVERAGE-REPORT.md](AUDIT-COVERAGE-REPORT.md) | التقرير الإحصائي الصادق لنسب التغطية والتحقق |
| 21 | [AI-IMPLEMENTATION-REFERENCE.md](AI-IMPLEMENTATION-REFERENCE.md) | الدليل المرجعي الموحد للوكلاء الذكيين للاستفادة من القاعدة |

---

## ملفات المساندة والبيانات الوصفية

- [AUDIT-PROGRESS.md](AUDIT-PROGRESS.md) — سجل المراحل الزمنية والتقدم أثناء الفحص.
- [metadata/screenshot-manifest.csv](metadata/screenshot-manifest.csv) — الفهرس الموحد لجميع اللقطات (`SCR-001` حتى `SCR-100`).
- [metadata/feature-index.csv](metadata/feature-index.csv) — الفهرس الموحد للميزات (`61` ميزة).
- [metadata/audit-statistics.json](metadata/audit-statistics.json) — الإحصاءات الرقمية النهائية للحزمة.
- [metadata/SHA256SUMS.txt](metadata/SHA256SUMS.txt) — بصمات التحقق `SHA-256` لجميع ملفات الحزمة.
