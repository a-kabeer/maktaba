# خريطة التنقل والانتقال بين الشاشات — NAVIGATION-MAP

تُفصل هذه الوثيقة جميع مسارات الوصول والانتقال بين النوافذ المستقلة (`Dialogs/Secondary Windows`) وألسنة مساحة العمل (`Tabs inside MainWindow`) والأجزاء المنقسمة المضمنة (`Split/Embedded Panes`).

---

## 1. مخطط التنقل العام من النافذة الرئيسية

```mermaid
flowchart TD
    Startup["تشغيل التطبيق (shamela.exe)"] -->|"أول تشغيل للإصدار"| ReleaseNotes["نافذة: جديد الإصدارات"]
    ReleaseNotes -->|"إغلاق X"| MainWin["النافذة الرئيسية (MainWindow)"]
    Startup -->|"جلسة مسترجعة أو فارغة"| MainWin

    MainWin -->|"كتاب F10"| SelectBook["نافذة: اختيار كتاب (SelectBook)"]
    SelectBook -->|"فتح كتاب / مؤخرا / المفضلة"| ReaderTab["تبويب قارئ الكتاب (DisplayBook)"]
    MainWin -->|"القرآن Ctrl+Q"| QuranTab["تبويب: القرآن الكريم (QuranWidget)"]
    MainWin -->|"البحث F3"| SearchWin["نافذة: البحث (SearchWindow)"]
    SearchWin -->|"تنفيذ البحث"| ResultsTab["تبويب نتائج البحث (WidgetResults)"]
    ResultsTab -->|"فتح موضع"| ReaderTab
    MainWin -->|"شريط البحث السريع + Enter"| ResultsTab
    MainWin -->|"الذكاء"| AiTab["تبويب: الذكاء (اسأل الشاملة)"]
    MainWin -->|"التحكم F2"| CtrlWin["نافذة: لوحة التحكم (ControlWindow)"]
    MainWin -->|"المراجع"| RefTab["تبويب: بيانات المؤلفين والكتب"]
    MainWin -->|"مذكرات"| MemoTab["تبويب: مذكرات"]
    MainWin -->|"تقييدات"| AnnotTab["تبويب: تقييدات"]
    MainWin -->|"جلسات Ctrl+L"| SavedWin["نافذة: المحفوظات (Saved)"]
    MainWin -->|"النوافذ"| SplitMenu["قائمة: النوافذ وتقسيم المساحة"]
    SplitMenu -->|"Ctrl+N"| NewWin["نافذة رئيسية جديدة (MainWindow #2)"]
    MainWin -->|"الخيارات Ctrl+O"| OptWin["نافذة: الخيارات (OptionsWindow)"]
    MainWin -->|"راسلنا"| EmailWin["نافذة: راسل المكتبة الشاملة"]
    EmailWin -->|"رابط: جديد الإصدار"| ReleaseNotes
    MainWin -->|"التبويبات المفتوحة Alt+T"| TabMenu["قائمة التبويبات المفتوحة"]
    TabMenu -->|"اختيار تبويب"| ReaderTab
```

*(المصدر المرافق: [`diagrams/navigation/app-navigation.mmd`](diagrams/navigation/app-navigation.mmd))*

---

## 2. تصنيف النوافذ والشاشات حسب نمط الاستضافة (`UI Hosting Model`)

| النمط | أمثلة الشاشات المرصودة | سلوك التركيز والإغلاق | اللقطات |
|---|---|---|---|
| **تبويبات مدمجة في `PaneTabBar`** | قارئ كتاب (`DisplayBook`)، `القرآن الكريم`، `نتائج البحث`، `تقييدات`، `مذكرات`، `بيانات المؤلفين والكتب`، `الذكاء`، `تخريج حديث`، `تراجم (ManList)` | التبديل بالنقر أو `Alt+T`؛ الإغلاق بـ `Esc` أو زر `x` أو قائمة السياق | `SCR-035, SCR-043..047, SCR-053` |
| **نوافذ مستقلة تابعة (`Secondary QWindowIcon`)** | `اختيار كتاب` (`F10`), `البحث` (`F3`), `لوحة التحكم` (`F2`), `المحفوظات` (`Ctrl+L`), `الخيارات` (`Ctrl+O`), `راسل المكتبة الشاملة`, `جديد الإصدارات` | تفتح عائمة فوق الرئيسية وتُغلق بـ `X` أو `إلغاء` دون إغلاق التبويبات | `SCR-010, SCR-013, SCR-019, SCR-038, SCR-046, SCR-048, SCR-089` |
| **لوحات تقسيم مضمنة داخل التبويب (`Splitter`)** | `Takreej` (يمين/يسار افتراضيًا)، `Man` و`TorqList` (أعلى/أسفل افتراضيًا)، `PdfGui` (عمودي افتراضيًا)، `Comments` (أعلى/أسفل) | تقسم التبويب الواحد داخليًا ويمكن ترقيتها لتبويب مستقل عبر `عرض ... في تبويب مستقل` | `SCR-055, SCR-056, SCR-071, SCR-073, SCR-074` |
| **نوافذ إضافية مستقلة (`MainWindow #2`)** | نافذة جديدة (`Ctrl+N`) أو أمر `نقل إلى نافذة جديدة` (`WIN-003`) | نافذة رئيسية كاملة مستقلة في شريط المهام وبجلسة تبويبات خاصة | `SCR-033` |

---

## 3. مخطط التحولات داخل القارئ ومساحة العمل

```mermaid
stateDiagram-v2
    [*] --> LandingOrSession: Launch App
    LandingOrSession --> SinglePaneWorkspace: Open Tab
    SinglePaneWorkspace --> VerticalSplitWorkspace: Select "مساحتان رأسيا"
    SinglePaneWorkspace --> HorizontalSplitWorkspace: Select "مساحتان أفقيا"
    VerticalSplitWorkspace --> SinglePaneWorkspace: Select "مساحة واحدة" or Close Pane Tabs
    HorizontalSplitWorkspace --> SinglePaneWorkspace: Select "مساحة واحدة" or Close Pane Tabs

    SinglePaneWorkspace --> BookReader: Open Book Tab
    BookReader --> ReaderWithTakhrij: Click "التخريج" Pill
    BookReader --> ReaderWithTarajim: Click "التراجم" or Inline Narrator
    BookReader --> ReaderWithIsnadTree: Click "طرق الحديث" Pill
    BookReader --> ReaderWithPDF: Press F11 or Click PDF Icon
    BookReader --> ReaderWithComments: Toggle "التعليقات" Bubble
    ReaderWithTakhrij --> StandaloneTakhrijTab: Click "عرض التخريج في تبويب مستقل"
    ReaderWithTarajim --> StandaloneManListTab: Click "عرض الترجمة في تبويب مستقل"
    ReaderWithIsnadTree --> StandaloneManListTab: Click "عرض الترجمة في تبويب مستقل"
    ReaderWithIsnadTree --> StandaloneIsnadTab: Click "عرض الشجرة في تبويب مستقل"
    BookReader --> SinglePaneWorkspace: Press Esc ("إغلاق التبويب الحالي")
```

![تقسيم النافذة إلى مساحتين رأسيا](screenshots/main-window/03-split-vertical.png)
*الشكل 1 (`SCR-032`): مساحة العمل مقسمة إلى مساحتين رأسيا.*
