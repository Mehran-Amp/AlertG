/// Bilingual international symbol display & search localizer.
///
/// Institutional standard for RTL & multilingual trading apps:
/// - Trading ticker (`BTC/USDT`, `XAU/USD`, `EUR/USD`, `NVDA`, `WTI`) stays 100% English LTR.
/// - Commodities, Indices, Forex, and CryptoMacro display localized subtitles in the user's language.
/// - Global Stocks & ETFs preserve authentic international brand names (`NVIDIA`, `Apple`, `Tesla`).
/// - Search supports bilingual aliases in Persian (`fa`), Arabic (`ar`), and Central Kurdish (`ckb`)
///   so typing e.g. «طلا», «الذهب», «زێڕ», «نفت», «بیت‌کوین», or «اپل» finds the exact instrument.
class SymbolLocalizer {
  SymbolLocalizer._();

  static const Map<String, Map<String, String>> _localizedAssetNames = {
    // --- Commodities ---
    'GOLD': {
      'fa': 'انس جهانی طلا',
      'ar': 'الذهب العالمي',
      'ckb': 'زێڕی جیهانی',
      'tr': 'Ons Altın (Küresel)',
      'de': 'Gold (Unze)',
      'es': 'Oro (Onza)',
      'fr': 'Or (Once)',
      'ru': 'Золото (унция)',
      'zh': '现货黄金',
    },
    'SILVER': {
      'fa': 'انس جهانی نقره',
      'ar': 'الفضة العالمية',
      'ckb': 'زیوی جیهانی',
      'tr': 'Ons Gümüş',
      'de': 'Silber (Unze)',
      'es': 'Plata (Onza)',
      'fr': 'Argent (Once)',
      'ru': 'Серебро (унция)',
      'zh': '现货白银',
    },
    'OIL_WTI': {
      'fa': 'نفت خام تگزاس (WTI)',
      'ar': 'خام غرب تكساس (WTI)',
      'ckb': 'نەوتی خاوی تێکساس (WTI)',
      'tr': 'WTI Ham Petrol',
      'de': 'WTI Rohöl',
      'es': 'Petróleo WTI',
      'fr': 'Pétrole Brut WTI',
      'ru': 'Нефть WTI',
      'zh': 'WTI 原油',
    },
    'OIL_BRENT': {
      'fa': 'نفت خام برنت',
      'ar': 'خام برنت',
      'ckb': 'نەوتی برێنت',
      'tr': 'Brent Petrol',
      'de': 'Brent Rohöl',
      'es': 'Petróleo Brent',
      'fr': 'Pétrole Brent',
      'ru': 'Нефть Brent',
      'zh': '布伦特原油',
    },
    'NATGAS': {
      'fa': 'گاز طبیعی',
      'ar': 'الغاز الطبيعي',
      'ckb': 'گازی سروشتی',
      'tr': 'Doğal Gaz',
      'de': 'Erdgas',
      'es': 'Gas Natural',
      'fr': 'Gaz Naturel',
      'ru': 'Природный газ',
      'zh': '天然气',
    },
    'COPPER': {
      'fa': 'مس جهانی',
      'ar': 'النحاس العالمي',
      'ckb': 'مسی جیهانی',
      'tr': 'Bakır',
      'de': 'Kupfer',
      'es': 'Cobre',
      'fr': 'Cuivre',
      'ru': 'Медь',
      'zh': '铜',
    },
    // --- Major Indices ---
    'SP500': {
      'fa': 'شاخص S&P 500 آمریکا',
      'ar': 'مؤشر S&P 500 الأمريكي',
      'ckb': 'نیشاندەری S&P 500 ئەمریکا',
      'tr': 'S&P 500 Endeksi',
      'de': 'S&P 500 Index',
      'es': 'Índice S&P 500',
      'fr': 'Indice S&P 500',
      'ru': 'Индекс S&P 500',
      'zh': '标普 500 指数',
    },
    'NASDAQ100': {
      'fa': 'شاخص نزدک ۱۰۰',
      'ar': 'مؤشر ناسداك 100',
      'ckb': 'نیشاندەری ناسداک ١٠٠',
      'tr': 'Nasdaq 100 Endeksi',
      'de': 'Nasdaq 100 Index',
      'es': 'Índice Nasdaq 100',
      'fr': 'Indice Nasdaq 100',
      'ru': 'Индекс Nasdaq 100',
      'zh': '纳斯达克 100 指数',
    },
    'DOWJONES': {
      'fa': 'شاخص داوجونز',
      'ar': 'مؤشر داو جونز',
      'ckb': 'نیشاندەری داوجۆنز',
      'tr': 'Dow Jones Endeksi',
      'de': 'Dow Jones Index',
      'es': 'Índice Dow Jones',
      'fr': 'Indice Dow Jones',
      'ru': 'Индекс Dow Jones',
      'zh': '道琼斯指数',
    },
    'DXY': {
      'fa': 'شاخص دلار آمریکا (DXY)',
      'ar': 'مؤشر الدولار الأمريكي (DXY)',
      'ckb': 'نیشاندەری دۆلاری ئەمریکی (DXY)',
      'tr': 'ABD Dolar Endeksi (DXY)',
      'de': 'US-Dollar-Index (DXY)',
      'es': 'Índice del Dólar (DXY)',
      'fr': 'Indice Dollar US (DXY)',
      'ru': 'Индекс доллара США (DXY)',
      'zh': '美元指数 (DXY)',
    },
    'VIX': {
      'fa': 'شاخص ترس و نوسان (VIX)',
      'ar': 'مؤشر التقلب والخوف (VIX)',
      'ckb': 'نیشاندەری ترس و هەڵبەزودابەز (VIX)',
      'tr': 'Korku ve Oynaklık Endeksi (VIX)',
      'de': 'Volatilitätsindex (VIX)',
      'es': 'Índice de Volatilidad (VIX)',
      'fr': 'Indice de Volatilité (VIX)',
      'ru': 'Индекс волатильности (VIX)',
      'zh': '恐慌波动率指数 (VIX)',
    },
    'US10Y': {
      'fa': 'بازده اوراق ۱۰ ساله آمریکا',
      'ar': 'عائد سندات الخزانة الأمريكية 10 سنوات',
      'ckb': 'قازانجی بۆندی ١٠ ساڵەی ئەمریکا',
      'tr': 'ABD 10 Yıllık Tahvil Getirisi',
      'de': 'US 10J Staatsanleihe',
      'es': 'Bono EE. UU. 10 Años',
      'fr': 'Obligation US 10 Ans',
      'ru': 'Доходность 10-летних США',
      'zh': '美国10年期国债收益率',
    },
    // --- Crypto Macro ---
    'TOTAL': {
      'fa': 'ارزش کل بازار رمزارزها (TOTAL)',
      'ar': 'إجمالي القيمة السوقية للكريبتو (TOTAL)',
      'ckb': 'کۆی بەهای بازاڕی کریپتۆ (TOTAL)',
      'tr': 'Toplam Kripto Piyasa Değeri (TOTAL)',
      'de': 'Krypto-Gesamtmarktkapitalisierung (TOTAL)',
      'es': 'Capitalización Total Cripto (TOTAL)',
      'fr': 'Capitalisation Totale Crypto (TOTAL)',
      'ru': 'Общая капитализация крипто (TOTAL)',
      'zh': '加密货币总市值 (TOTAL)',
    },
    'TOTAL2': {
      'fa': 'ارزش بازار کریپتو بدون بیت‌کوین (TOTAL2)',
      'ar': 'قيمة سوق الكريبتو بدون بيتكوين (TOTAL2)',
      'ckb': 'بازاڕی کریپتۆ بەبێ بیتکۆین (TOTAL2)',
      'tr': 'BTC Hariç Kripto Piyasa Değeri (TOTAL2)',
      'de': 'Krypto-Marktkap. ohne BTC (TOTAL2)',
      'es': 'Cap. Cripto sin BTC (TOTAL2)',
      'fr': 'Cap. Crypto hors BTC (TOTAL2)',
      'ru': 'Капитализация крипто без BTC (TOTAL2)',
      'zh': '剔除 BTC 总市值 (TOTAL2)',
    },
    'TOTAL3': {
      'fa': 'ارزش آلت‌کوین‌ها بدون BTC و ETH (TOTAL3)',
      'ar': 'قيمة العملات البديلة بدون BTC و ETH (TOTAL3)',
      'ckb': 'بازاڕی ئاڵتکۆین بەبێ BTC و ETH (TOTAL3)',
      'tr': 'BTC ve ETH Hariç Altcoin Değeri (TOTAL3)',
      'de': 'Altcoin-Marktkap. ohne BTC & ETH (TOTAL3)',
      'es': 'Cap. Altcoins sin BTC y ETH (TOTAL3)',
      'fr': 'Cap. Altcoins hors BTC & ETH (TOTAL3)',
      'ru': 'Капитализация альткоинов (TOTAL3)',
      'zh': '山寨币总市值 (TOTAL3)',
    },
    'BTC.D': {
      'fa': 'دامیننس بیت‌کوین (BTC.D)',
      'ar': 'هيمنة البيتكوين (BTC.D)',
      'ckb': 'باڵادەستی بیتکۆین (BTC.D)',
      'tr': 'Bitcoin Hakimiyeti (BTC.D)',
      'de': 'Bitcoin-Dominanz (BTC.D)',
      'es': 'Dominancia de Bitcoin (BTC.D)',
      'fr': 'Dominance Bitcoin (BTC.D)',
      'ru': 'Доминирование Bitcoin (BTC.D)',
      'zh': '比特币市占率 (BTC.D)',
    },
    'USDT.D': {
      'fa': 'دامیننس تتر (USDT.D)',
      'ar': 'هيمنة التيثر (USDT.D)',
      'ckb': 'باڵادەستی تێزەر (USDT.D)',
      'tr': 'Tether Hakimiyeti (USDT.D)',
      'de': 'Tether-Dominanz (USDT.D)',
      'es': 'Dominancia de Tether (USDT.D)',
      'fr': 'Dominance Tether (USDT.D)',
      'ru': 'Доминирование Tether (USDT.D)',
      'zh': '泰达币市占率 (USDT.D)',
    },
    'ETH.D': {
      'fa': 'دامیننس اتریوم (ETH.D)',
      'ar': 'هيمنة الإيثيريوم (ETH.D)',
      'ckb': 'باڵادەستی ئیسریۆم (ETH.D)',
      'tr': 'Ethereum Hakimiyeti (ETH.D)',
      'de': 'Ethereum-Dominanz (ETH.D)',
      'es': 'Dominancia de Ethereum (ETH.D)',
      'fr': 'Dominance Ethereum (ETH.D)',
      'ru': 'Доминирование Ethereum (ETH.D)',
      'zh': '以太坊市占率 (ETH.D)',
    },
    'CRYPTO_FGI': {
      'fa': 'شاخص ترس و طمع کریپتو (0-100)',
      'ar': 'مؤشر الخوف والطمع للكريبتو (0-100)',
      'ckb': 'نیشاندەری ترس و تەماعی کریپتۆ (0-100)',
      'tr': 'Kripto Korku ve Açgözlülük Endeksi',
      'de': 'Krypto Fear & Greed Index',
      'es': 'Índice de Miedo y Codicia Cripto',
      'fr': 'Indice Peur & Cupidité Crypto',
      'ru': 'Индекс страха и жадности крипто',
      'zh': '加密货币恐慌与贪婪指数',
    },
  };

  /// Alias canonicalization for Yahoo/catalog symbols -> canonical key above.
  static const Map<String, String> _symbolCanonicalMap = {
    'GC=F': 'GOLD',
    'XAUUSD': 'GOLD',
    'XAU/USD': 'GOLD',
    'XAU': 'GOLD',
    'SI=F': 'SILVER',
    'XAGUSD': 'SILVER',
    'XAG/USD': 'SILVER',
    'CL=F': 'OIL_WTI',
    'WTI': 'OIL_WTI',
    'BZ=F': 'OIL_BRENT',
    'BRENT': 'OIL_BRENT',
    'NG=F': 'NATGAS',
    'HG=F': 'COPPER',
    '^GSPC': 'SP500',
    'SPX': 'SP500',
    '^IXIC': 'NASDAQ100',
    '^NDX': 'NASDAQ100',
    '^DJI': 'DOWJONES',
    'DX-Y.NYB': 'DXY',
    '^VIX': 'VIX',
    '^TNX': 'US10Y',
  };

  /// Currency names for automatic localized Forex pair subtitles (e.g. `EURUSD` -> «یورو / دلار آمریکا»).
  static const Map<String, Map<String, String>> _currencyNames = {
    'USD': {'fa': 'دلار آمریکا', 'ar': 'الدولار الأمريكي', 'ckb': 'دۆلاری ئەمریکی', 'tr': 'ABD Doları', 'de': 'US-Dollar', 'es': 'Dólar USD', 'fr': 'Dollar US', 'ru': 'Доллар США', 'zh': '美元'},
    'EUR': {'fa': 'یورو', 'ar': 'اليورو', 'ckb': 'یۆرۆ', 'tr': 'Euro', 'de': 'Euro', 'es': 'Euro', 'fr': 'Euro', 'ru': 'Евро', 'zh': '欧元'},
    'GBP': {'fa': 'پوند انگلیس', 'ar': 'الجنيه الإسترليني', 'ckb': 'پاوەندی بەریتانی', 'tr': 'İngiliz Sterlini', 'de': 'Britisches Pfund', 'es': 'Libra Esterlina', 'fr': 'Livre Sterling', 'ru': 'Фунт стерлингов', 'zh': '英镑'},
    'JPY': {'fa': 'ین ژاپن', 'ar': 'الين الياباني', 'ckb': 'یەنی ژاپۆنی', 'tr': 'Japon Yeni', 'de': 'Japanischer Yen', 'es': 'Yen Japonés', 'fr': 'Yen Japonais', 'ru': 'Японская иена', 'zh': '日元'},
    'CHF': {'fa': 'فرانک سوئیس', 'ar': 'الفرنك السويسري', 'ckb': 'فرانکی سویسری', 'tr': 'İsviçre Frangı', 'de': 'Schweizer Franken', 'es': 'Franco Suizo', 'fr': 'Franc Suisse', 'ru': 'Швейцарский франк', 'zh': '瑞士法郎'},
    'AUD': {'fa': 'دلار استرالیا', 'ar': 'الدولار الأسترالي', 'ckb': 'دۆلاری ئوسترالی', 'tr': 'Avustralya Doları', 'de': 'Australischer Dollar', 'es': 'Dólar Australiano', 'fr': 'Dollar Australien', 'ru': 'Австралийский доллар', 'zh': '澳元'},
    'CAD': {'fa': 'دلار کانادا', 'ar': 'الدولار الكندي', 'ckb': 'دۆلاری کەنەدی', 'tr': 'Kanada Doları', 'de': 'Kanadischer Dollar', 'es': 'Dólar Canadiense', 'fr': 'Dollar Canadien', 'ru': 'Канадский доллар', 'zh': '加元'},
    'NZD': {'fa': 'دلار نیوزیلند', 'ar': 'الدولار النيوزيلندي', 'ckb': 'دۆلاری نیوزلەندی', 'tr': 'Yeni Zelanda Doları', 'de': 'Neuseeland-Dollar', 'es': 'Dólar Neozelandés', 'fr': 'Dollar Néo-Zélandais', 'ru': 'Новозеландский доллар', 'zh': '纽元'},
    'TRY': {'fa': 'لیر ترکیه', 'ar': 'الليرة التركية', 'ckb': 'لیرەی تورکی', 'tr': 'Türk Lirası', 'de': 'Türkische Lira', 'es': 'Lira Turca', 'fr': 'Livre Turque', 'ru': 'Турецкая лира', 'zh': '土耳其里拉'},
    'CNY': {'fa': 'یوان چین', 'ar': 'اليوان الصيني', 'ckb': 'یوانی چینی', 'tr': 'Çin Yuanı', 'de': 'Chinesischer Yuan', 'es': 'Yuan Chino', 'fr': 'Yuan Chinois', 'ru': 'Китайский юань', 'zh': '人民币'},
    'AED': {'fa': 'درهم امارات', 'ar': 'الدرهم الإماراتي', 'ckb': 'درهەمی ئیماراتی', 'tr': 'BAE Dirhemi', 'de': 'VAE-Dirham', 'es': 'Dírham EAU', 'fr': 'Dirham EAU', 'ru': 'Дирхам ОАЭ', 'zh': '阿联酋迪拉姆'},
    'XAU': {'fa': 'طلا', 'ar': 'الذهب', 'ckb': 'زێڕ', 'tr': 'Altın', 'de': 'Gold', 'es': 'Oro', 'fr': 'Or', 'ru': 'Золото', 'zh': '黄金'},
    'XAG': {'fa': 'نقره', 'ar': 'الفضة', 'ckb': 'زیو', 'tr': 'Gümüş', 'de': 'Silber', 'es': 'Plata', 'fr': 'Argent', 'ru': 'Серебро', 'zh': '白银'},
  };

  /// Multilingual search aliases (Persian, Arabic, Kurdish, etc.) for flagship assets,
  /// crypto leaders, and mega-cap brands — enabling bilingual search while keeping tickers clean.
  static const Map<String, List<String>> _searchAliases = {
    'GOLD': ['طلا', 'انس', 'اونس', 'الذهب', 'ذهب', 'زێڕ', 'زیر', 'gold', 'xau', 'altin', 'золото', '黄金'],
    'SILVER': ['نقره', 'الفضة', 'فضة', 'زیو', 'silver', 'xag', 'gumus', 'серебро', '白银'],
    'OIL_WTI': ['نفت', 'تگزاس', 'النفط', 'بترول', 'نەوت', 'oil', 'wti', 'petrol', 'нефть', '原油'],
    'OIL_BRENT': ['نفت', 'برنت', 'النفط', 'نەوت', 'brent', 'oil', 'нефть', '布伦特'],
    'NATGAS': ['گاز', 'الغاز', 'غاز', 'گاز', 'gas', 'natgas', 'газ', '天然气'],
    'COPPER': ['مس', 'النحاس', 'نحاس', 'مس', 'copper', 'медь', '铜'],
    'SP500': ['اس اند پی', 'شاخص آمریکا', 'مؤشر', 'sp500', 's&p'],
    'NASDAQ100': ['نزدک', 'ناسداك', 'ناسداک', 'nasdaq', 'ndx'],
    'DXY': ['شاخص دلار', 'مؤشر الدولار', 'دۆلار', 'dollar index', 'dxy'],
    'BTC': ['بیتکوین', 'بیت کوین', 'بیت‌کوین', 'بيتكوين', 'البيتكوين', 'بیتکۆین', 'bitcoin', '比特币'],
    'ETH': ['اتریوم', 'إيثيريوم', 'ايثيريوم', 'ئیسریۆم', 'ethereum', '以太坊'],
    'USDT': ['تتر', 'تيثر', 'تێزەر', 'tether', '泰达币'],
    'BNB': ['بایننس', 'بایننس کوین', 'بينانس', 'binance'],
    'SOL': ['سولانا', 'سۆلانا', 'solana'],
    'XRP': ['ریپل', 'ريبل', 'ڕیپڵ', 'ripple'],
    'TON': ['تون', 'تون کوین', 'تونكوين', 'toncoin'],
    'DOGE': ['دوج', 'دوج کوین', 'دوجكوين', 'dogecoin'],
    'ADA': ['کاردانو', 'كاردانو', 'cardano'],
    'NVDA': ['انویدیا', 'إنفيديا', 'انفيديا', 'ئێنڤیدیا', 'nvidia', '英伟达'],
    'AAPL': ['اپل', 'آپل', 'أبل', 'ابل', 'ئەپڵ', 'apple', '苹果'],
    'TSLA': ['تسلا', 'تيسلا', 'تێسلا', 'tesla', '特斯拉'],
    'MSFT': ['مایکروسافت', 'مايكروسوفت', 'مایکرۆسۆفت', 'microsoft', '微软'],
    'GOOGL': ['گوگل', 'جوجل', 'غوغل', 'گووگڵ', 'google', 'alphabet', '谷歌'],
    'AMZN': ['آمازون', 'امازون', 'أمازون', 'ئەمازۆن', 'amazon', '亚马逊'],
    'META': ['متا', 'ميتا', 'مێتا', 'فیسبوک', 'meta', 'facebook'],
  };

  static String _normalize(String s) {
    return s
        .toLowerCase()
        .replaceAll('ي', 'ی')
        .replaceAll('ك', 'ک')
        .replaceAll('ة', 'ه')
        .replaceAll('أ', 'ا')
        .replaceAll('إ', 'ا')
        .replaceAll('آ', 'ا')
        .replaceAll('\u200c', ' ')
        .trim();
  }

  static String _canonicalKey(String symbol) {
    final upper = symbol.trim().toUpperCase();
    return _symbolCanonicalMap[upper] ?? upper;
  }

  /// Tries to format a Forex pair like `EURUSD`, `EURUSD=X`, or `EUR/USD` into a localized pair name.
  static String? _localizeForexPair(String symbol, String lang) {
    if (lang == 'en') return null;
    final clean = symbol.trim().toUpperCase().replaceAll('=X', '').replaceAll('/', '').replaceAll('-', '');
    if (clean.length != 6) return null;
    final base = clean.substring(0, 3);
    final quote = clean.substring(3, 6);
    final baseLoc = _currencyNames[base]?[lang];
    final quoteLoc = _currencyNames[quote]?[lang];
    if (baseLoc == null || quoteLoc == null) return null;
    return '$baseLoc / $quoteLoc';
  }

  /// Returns the clean localized display subtitle for an international instrument:
  /// - Stocks & ETFs: keeps authentic brand name (`nameEn`) so tickers/brands stay professional.
  /// - Commodities, Indices, Forex, CryptoMacro: returns localized name in [lang] when available.
  static String displayName({
    required String symbol,
    required String nameEn,
    String? nameFa,
    required String category,
    required String lang,
  }) {
    final normCat = category.trim().toLowerCase();

    // Global Stocks & ETFs keep clean international brand names (e.g. NVIDIA, Apple, SPDR S&P 500 ETF).
    if (normCat == 'stocks' || normCat == 'stock' || normCat == 'etf') {
      return nameEn.isNotEmpty ? nameEn : symbol;
    }

    if (lang == 'en') {
      return nameEn.isNotEmpty ? nameEn : symbol;
    }

    // Preserve curated catalog Persian names when provided (e.g. 'انس طلای جهانی (Gold XAU/USD)').
    if (lang == 'fa' &&
        nameFa != null &&
        nameFa.trim().isNotEmpty &&
        nameFa.trim() != nameEn.trim()) {
      return nameFa.trim();
    }

    final canon = _canonicalKey(symbol);
    final direct = _localizedAssetNames[canon]?[lang];
    if (direct != null && direct.isNotEmpty) {
      return direct;
    }

    if (normCat == 'forex') {
      final fx = _localizeForexPair(symbol, lang);
      if (fx != null) return fx;
    }

    return nameEn.isNotEmpty ? nameEn : symbol;
  }

  /// Matches [rawQuery] against symbol ticker, English name, Persian name,
  /// localized subtitle in [lang], AND bilingual search aliases (fa/ar/ckb/en).
  static bool matchesQuery({
    required String symbol,
    required String nameEn,
    String? nameFa,
    String? marketName,
    required String category,
    required String rawQuery,
    required String lang,
  }) {
    final q = _normalize(rawQuery);
    if (q.isEmpty) return true;

    if (_normalize(symbol).contains(q)) return true;
    if (_normalize(nameEn).contains(q)) return true;
    if (nameFa != null && _normalize(nameFa).contains(q)) return true;
    if (marketName != null && _normalize(marketName).contains(q)) return true;

    final locDisplay = displayName(
      symbol: symbol,
      nameEn: nameEn,
      nameFa: nameFa,
      category: category,
      lang: lang,
    );
    if (_normalize(locDisplay).contains(q)) return true;

    // Also check aliases for canonical key or base crypto/stock ticker (e.g. BTCUSDT -> BTC)
    final canon = _canonicalKey(symbol);
    final aliases = _searchAliases[canon];
    if (aliases != null) {
      for (final a in aliases) {
        if (_normalize(a).contains(q)) return true;
      }
    }

    // Check Forex currency names in user language (e.g. searching «یورو» or «اليورو» or «یۆرۆ»)
    final cleanUpper = symbol.trim().toUpperCase().replaceAll('=X', '').replaceAll('/', '').replaceAll('-', '');
    if (cleanUpper.length == 6) {
      final fxName = _localizeForexPair(cleanUpper, lang);
      if (fxName != null && _normalize(fxName).contains(q)) return true;
    }

    // Check crypto base ticker aliases (e.g. BTC/USDT -> BTC)
    final baseTicker = cleanUpper.replaceAll(RegExp(r'(USDT|USDC|USD|BUSD|FDUSD|TMN|IRT|EUR)$'), '');
    if (baseTicker.isNotEmpty && baseTicker != canon) {
      final baseAliases = _searchAliases[baseTicker];
      if (baseAliases != null) {
        for (final a in baseAliases) {
          if (_normalize(a).contains(q)) return true;
        }
      }
    }

    return false;
  }
}
