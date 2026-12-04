# Python Backend مجاني — Render Free

تم تجهيز Backend داخل `deploy/render-free/` باستخدام Docker وFastAPI وlibtorrent.

## خطة الاستضافة

يُنشأ Web Service بخطة `Free` فقط. لا تختَر Starter أو أي خطة مدفوعة، ولا تضف Disk أو Worker أو قاعدة بيانات.

القيود الرسمية للخطة المجانية:
- 512 MB RAM و0.1 CPU للخدمة. 
- 750 ساعة تشغيل مجانية شهريًا لكل Workspace.
- تتوقف الخدمة بعد 15 دقيقة بلا طلبات واردة، ويستغرق إيقاظها عادةً نحو دقيقة.
- نظام الملفات مؤقت؛ ملفات التورنت والمهام تختفي عند إعادة التشغيل أو السكون.
- Render قد يعيد تشغيل الخدمة في أي وقت.
- حركة البيانات الصادرة لها حصة شهرية؛ تجاوزها مع وسيلة دفع مسجلة قد يؤدي إلى رسوم إضافية، أما دون وسيلة دفع فقد تتوقف الخدمات المجانية حتى بداية الشهر التالي.
- قد يوقف Render خدمة تولّد حجمًا غير معتاد من الاتصالات الصادرة. لذلك تنزيل التورنت/البث عبر الإنترنت ليس استخدامًا مضمونًا على الخطة المجانية.

المراجع: https://render.com/docs/free و https://render.com/docs/compute-plans

## إعداد الخدمة

- Repository: `https://github.com/youef/app_apk`
- Branch: `main`
- Runtime: `docker`
- Plan: `free`
- Docker context: `deploy/render-free`
- Dockerfile: `deploy/render-free/Dockerfile`
- Region: `singapore` (أقرب خيار متاح عادةً للمستخدمين في السعودية؛ يمكن تغييره إذا لزم)

بعد النشر، افحص:
- `https://<service>.onrender.com/health`
- `https://<service>.onrender.com/docs`

## ربط المشغّل

افتح صفحة المشغّل، ألصق رابط الخدمة `https://<service>.onrender.com` في حقل **رابط Python Backend المجاني**، وأدخل قيمة متغير البيئة `API_KEY` في حقل مفتاح الوصول (لا تحفظها في GitHub)، ثم استخدم زر **تشغيل عبر Python Backend**. مفتاح API يحمي إنشاء المهام وقراءة حالتها، ويصدر الخادم رمز بث مؤقتًا خاصًا بكل مهمة.

## واجهات API

- `GET /health`
- `POST /api/torrents` مع JSON `{"magnet":"magnet:?xt=urn:btih:..."}`
- `GET /api/torrents/{id}`
- `GET /api/torrents/{id}/files/{file_index}/stream?stream_key=...` مع دعم Range (رمز خاص بالمهمة)
- `DELETE /api/torrents/{id}`

الخادم يحدّ عدد المهام النشطة عالميًا باثنتين، ومهمة واحدة لكل عنوان IP، ويحذف المهام الخاملة. لا تستخدمه كمخزن دائم أو خدمة بث عامة.

لا يُستخدم إلا مع مصادر وملفات تملك حق الوصول إليها. لا يتجاوز DRM أو الاشتراكات.
