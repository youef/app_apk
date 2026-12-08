# العز TV — تطبيق iOS أصلي

هذا المسار مشروع iOS مستقل مبني بـ SwiftUI وAVKit، وليس WKWebView أو صفحة ويب.

## الحالة الحالية
- واجهة أصلية عربية RTL بهوية سينمائية داكنة ولمسات حمراء.
- تسجيل دخول Supabase باستخدام اسم المستخدم وكلمة المرور بنفس آلية Android: username@members.alezz.invalid.
- حفظ refresh token في Keychain، والتحقق من حالة العضوية والصلاحية من Auth metadata.
- تحميل الكتالوج المنشور من جداول aseel_movies وaseel_series وaseel_channels وaseel_categories.
- تفاصيل العمل ومشغل AVPlayer أصلي.
- GitHub Actions يبني IPA غير موقّع للاستيراد والتوقيع محلياً عبر SideStore.

## حدود يجب اختبارها قبل النشر
النسخة الأولى هي أساس أصلي قابل للبناء، وليست ادعاءً بأن كل وظائف Android نُقلت. يلزم اختبار بيانات Supabase الفعلية وحقول الجداول، الحسابات، روابط HLS/DRM، الحلقات، سجل المشاهدة، وحقوق تشغيل كل مصدر. لا يحتوي المستودع على مفاتيح service_role أو شهادات Apple.

## بناء IPA عبر GitHub Actions
1. افتح تبويب Actions في GitHub.
2. شغّل workflow المسمى Build unsigned iOS IPA.
3. بعد نجاحه نزّل artifact باسم alezz-ios-unsigned-ipa.
4. فك الضغط عن artifact إذا كان ZIP يحتوي على IPA.
5. استورد IPA في SideStore ليتم توقيعه بحساب Apple الخاص بك.

الـ IPA غير الموقّع لا يعمل مباشرة قبل توقيعه. حساب Apple المجاني يفرض حدود التوقيع المعروفة لدى Apple/SideStore، وتجديد التوقيع مطلوب دورياً.

## المتطلبات
- Xcode 16 أو أحدث على GitHub macOS runner.
- iOS deployment target: 15.0.
- اتصال إنترنت بخدمة Supabase.
