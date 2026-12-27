/// The «داخلی / خارجی» axis — the place where the *advertisement or report
/// is placed*, never where the seller lives.
///
/// An Iranian seller can place an ad on Telegram; a channel on Bale is
/// "domestic" not because of its audience but because of its platform. This
/// module is the single place that names the axis, ported from qwenscanner
/// `platforms.js` (2026-12-27) so the internal engine and the server agree
/// byte-for-byte on what `platform_scope` means.
///
/// It must never be confused with `cityScope` (`place_scope` on the server),
/// which is about where the *seller* is («این فروشنده در شهر x و در ایران
/// فعالیت دارد»). A source on Instagram is «خارجی» even if its seller is in
/// Tehran; a source on Eitaa is «ایرانی» even if its seller is in Dubai.
class PlatformInfo {
  final String name;

  /// `iran`, `foreign` or `web`.
  final String scope;

  /// The list it belongs to: 0 sites, 1 foreign messengers, 2 Iranian ones.
  final int part;
  const PlatformInfo(this.name, this.scope, this.part);
}

/// `kind` → what it is. `virasty` (ایران، همتای توییتر ایرانی) is classified
/// here even though the app owns no reader for it yet; it lists as domestic,
/// the same as `soroush`/`igap`/`gap`, and the axis stays honest.
const platforms = <String, PlatformInfo>{
  'site': PlatformInfo('وب‌سایت', 'web', 0),
  'telegram': PlatformInfo('تلگرام', 'foreign', 1),
  'instagram': PlatformInfo('اینستاگرام', 'foreign', 1),
  'whatsapp': PlatformInfo('واتساپ', 'foreign', 1),
  'eitaa': PlatformInfo('ایتا', 'iran', 2),
  'bale': PlatformInfo('بله', 'iran', 2),
  'rubika': PlatformInfo('روبیکا', 'iran', 2),
  'soroush': PlatformInfo('سروش پلاس', 'iran', 2),
  'igap': PlatformInfo('آی‌گپ', 'iran', 2),
  'gap': PlatformInfo('گپ', 'iran', 2),
  'virasty': PlatformInfo('ویراستی', 'iran', 2),
};

const platformScopeList = ['iran', 'foreign', 'web'];

const platformScopeNames = <String, String>{
  'iran': 'پیام‌رسان ایرانی',
  'foreign': 'پیام‌رسان خارجی',
  'web': 'وب‌سایت',
};

/// How a source of [kind] is published. An unknown kind is a website — the
/// conservative answer, matching the server's `?? 'web'`.
String platformScopeOf(String kind) => platforms[kind]?.scope ?? 'web';

/// Persian name of the platform of [kind], `''` when unknown.
String platformNameOf(String kind) => platforms[kind]?.name ?? '';

/// Display name of the scope of [kind], `''` when unknown.
String platformScopeNameOf(String kind) =>
    platformScopeNames[platformScopeOf(kind)] ?? '';

/// The list [kind] belongs to, derived from the platform alone.
int platformPartOf(String kind) => platforms[kind]?.part ?? 0;
