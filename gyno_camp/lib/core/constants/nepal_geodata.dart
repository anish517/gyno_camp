/// Nepal Administrative Geography — 7 Provinces → 77 Districts → Palikas (Municipalities / Rural Municipalities)
class NepalGeodata {
  static const Map<String, List<String>> districtsByProvince = {
    'Koshi': [
      'Taplejung', 'Panchthar', 'Ilam', 'Jhapa', 'Morang', 'Sunsari', 'Dhankuta', 'Terhathum', 'Sankhuwasabha', 'Bhojpur', 'Solukhumbu', 'Okhaldhunga', 'Khotang', 'Udayapur',
    ],
    'Madhesh': [
      'Saptari', 'Siraha', 'Dhanusha', 'Mahottari', 'Sarlahi', 'Rautahat', 'Bara', 'Parsa',
    ],
    'Bagmati': [
      'Sindhuli', 'Ramechhap', 'Dolakha', 'Sindhupalchok', 'Kavrepalanchok', 'Lalitpur', 'Bhaktapur', 'Kathmandu', 'Nuwakot', 'Rasuwa', 'Dhading', 'Makwanpur', 'Chitwan',
    ],
    'Gandaki': [
      'Gorkha', 'Manang', 'Mustang', 'Myagdi', 'Kaski', 'Lamjung', 'Tanahu', 'Nawalpur', 'Syangja', 'Parbat', 'Baglung',
    ],
    'Lumbini': [
      'Gulmi', 'Palpa', 'Nawalparasi (West)', 'Rupandehi', 'Kapilvastu', 'Arghakhanchi', 'Pyuthan', 'Rolpa', 'East Rukum', 'Dang', 'Banke', 'Bardiya',
    ],
    'Karnali': [
      'Dolpa', 'Mugu', 'Humla', 'Jumla', 'Kalikot', 'Dailekh', 'Jajarkot', 'West Rukum', 'Salyan', 'Surkhet',
    ],
    'Sudurpashchim': [
      'Bajura', 'Bajhang', 'Achham', 'Doti', 'Dadeldhura', 'Baitadi', 'Darchula', 'Kanchanpur', 'Kailali',
    ],
  };

  static const Map<String, List<String>> palikasByDistrict = {
    'Bhojpur': [
      'Bhojpur', 'Shadananda', 'Aamchok', 'Arun', 'Hatuwagadhi', 'Pauwadungma',
      'Ramprasad Rai', 'Salpasilichho', 'Tyamke Maiyunm',
    ],
    'Dhankuta': [
      'Dhankuta', 'Mahalaxmi', 'Pakhribas', 'Chaubise', 'Chhathar Jorpati', 'Sahidbhumi',
      'Sangurigadhi',
    ],
    'Ilam': [
      'Deumai', 'Ilam', 'Mai', 'Suryodaya', 'Chulachuli', 'Fakphokthum', 'Maijogmai',
      'Mangsebung', 'Rong', 'Sandakpur',
    ],
    'Jhapa': [
      'Arjundhara', 'Bhadrapur', 'Birtamod', 'Damak', 'Gauradaha', 'Kankai',
      'Mechinagar', 'Shivasatakshi', 'Barhadashi', 'Buddhashanti', 'Gauriganj',
      'Haldibari', 'Jhapa', 'Kachankawal', 'Kamal',
    ],
    'Khotang': [
      'Diktel Rupakot Majhuwagadhi', 'Halesi Tuwachung', 'Ainselukhark', 'Barahapokhari',
      'Diprung Chuichumma', 'Jantedhunga', 'Kepilasgadhi', 'Khotehang', 'Rawabesi',
      'Sakela',
    ],
    'Morang': [
      'Belbari', 'Biratnagar Metropolitan City', 'Letang', 'Pathari Sanischare',
      'Rangeli', 'Ratuwamai', 'Sundarharaicha', 'Sunbarshi', 'Urlabari', 'Budhiganga',
      'Dhanpalthan', 'Gramthan', 'Jahada', 'Kanepokhari', 'Katahari', 'Kerabari',
      'Miklajung',
    ],
    'Okhaldhunga': [
      'Siddhicharan', 'Champadevi', 'Chisankhugadhi', 'Khijidemba', 'Likhu',
      'Manebhanjyang', 'Molung', 'Sunkoshi',
    ],
    'Panchthar': [
      'Fidim', 'Falelung', 'Falgunanda', 'Hilihang', 'Kummayak', 'Miklajung', 'Tumbewa',
      'Yangwarak',
    ],
    'Sankhuwasabha': [
      'Chainpur', 'Dharmadevi', 'Khandbari', 'Madi', 'Panchakhapan', 'Bhotkhola',
      'Chichila', 'Makalu', 'Sabha Pokhari', 'Silichong',
    ],
    'Solukhumbu': [
      'Solududhkunda', 'Dudhkoshi', 'Dudhkaushika', 'Khumbu Pasanglhamu', 'Likhu Pike',
      'Mahakulung', 'Nechasalyan', 'Sotang',
    ],
    'Sunsari': [
      'Barahakshetra', 'Dharan Sub-Metropolitan', 'Duhabi', 'Inaruwa',
      'Itahari Sub-Metropolitan', 'Ramdhuni', 'Barju', 'Bhokraha Narasimha', 'Dewanganj',
      'Gadhi', 'Harinagar', 'Koshi',
    ],
    'Taplejung': [
      'Fungling', 'Aathrai Triveni', 'Faktanglung', 'Maiwakhola', 'Meringden',
      'Mikwakhola', 'Sidingwa', 'Sirijangha', 'Yangwarak',
    ],
    'Terhathum': [
      'Laligurans', 'Myanglung', 'Aathrai', 'Chhathar', 'Menchayayem', 'Phedap',
    ],
    'Udayapur': [
      'Belaka', 'Chaudandigadhi', 'Katari', 'Triyuga', 'Rautamai', 'Sunkoshi', 'Tapli',
      'Udayapurgadhi',
    ],
    'Bara': [
      'Jitpur Simara Sub-Metropolitan', 'Kalaiya Sub-Metropolitan', 'Kolhabi',
      'Mahagadhimai', 'Nijgadh', 'Simraungadh', 'Adarsh Kotwal', 'Baragadhi',
      'Bishrampur', 'Devtal', 'Feta', 'Karaiyamai', 'Pacharauta', 'Parwanipur',
      'Prasuni', 'Suwarna',
    ],
    'Dhanusha': [
      'Chhireshwarnath', 'Dhanusadham', 'Ganeshman Charnath', 'Hansapur',
      'Janakpurdham Sub-Metropolitan', 'Kamala', 'Mithila', 'Mithila Bihari', 'Nagarain',
      'Sabaila', 'Sahidnagar', 'Bideha', 'Aurahi', 'Bateshwar', 'Dhanauji',
      'Janaknandani', 'Lakshminiya', 'Mukhiyapatti Musaharniya',
    ],
    'Mahottari': [
      'Aurahi', 'Balawa', 'Bardibas', 'Bhangaha', 'Gaushala', 'Jaleshwor', 'Loharpatti',
      'Manara Shiswa', 'Matihani', 'Ramgopalpur', 'Ekdara', 'Mahottari', 'Pipara',
      'Samsi', 'Sonama',
    ],
    'Parsa': [
      'Bahudarmai', 'Birgunj Metropolitan City', 'Parsagadhi', 'Pokhariya',
      'Bindabasini', 'Chhipaharmai', 'Dhobini', 'Jagarnathpur', 'Jirabhawani',
      'Kalikamai', 'Pakahamainpur', 'Paterwa Sugauli', 'Sakhuwa Prasauni', 'Thori',
    ],
    'Rautahat': [
      'Baudhimai', 'Brindaban', 'Chandrapur', 'Dewahi Gonahi', 'Gadhimai', 'Garuda',
      'Gaur', 'Gujara', 'Ishanath', 'Katahariya', 'Madhav Narayan', 'Maulapur', 'Paroha',
      'Phatuwa Bijaypur', 'Rajdevi', 'Rajpur', 'Durga Bhagawati', 'Yamunamai',
    ],
    'Saptari': [
      'Bodebarsain', 'Dakneshwari', 'Hanumannagar Kankalini', 'Kanchanrup', 'Khadak',
      'Rajbiraj', 'Sambhunath', 'Saptakoshi', 'Surunga', 'Agnisair Krishna Savaran',
      'Balan-Bihul', 'Bishnupur', 'Chhinnamasta', 'Mahadeva', 'Rupani',
      'Tilathi Koiladi', 'Tirahut', 'Belhi Chapena',
    ],
    'Sarlahi': [
      'Bagmati', 'Balara', 'Barahathawa', 'Godaita', 'Haripur', 'Haripurwa', 'Hariwan',
      'Ishworpur', 'Kabilasi', 'Lalbandi', 'Malangwa', 'Basbariya', 'Bishnu',
      'Brahmapuri', 'Chakraghatta', 'Chandranagar', 'Dhankaul', 'Kaudena', 'Parsa',
      'Ramnagar',
    ],
    'Siraha': [
      'Dhangadhimai', 'Golbazar', 'Kalyanpur', 'Karjanha', 'Lahan', 'Mirchaiya',
      'Siraha', 'Sukhipur', 'Arnama', 'Aurahi', 'Bariyarpatti', 'Bhagwanpur',
      'Bishnupur', 'Laxmipur Patari', 'Naraha', 'Navarajpur', 'Sakhuwanankarkatti',
    ],
    'Bhaktapur': [
      'Bhaktapur', 'Changunarayan', 'Madhyapur Thimi', 'Suryabinayak',
    ],
    'Chitwan': [
      'Bharatpur Metropolitan City', 'Kalika', 'Khairahani', 'Madi', 'Rapti',
      'Ratnanagar', 'Ichhyakamana',
    ],
    'Dhading': [
      'Dhunibeshi', 'Nilkantha', 'Benighat Rorang', 'Gajuri', 'Galchhi', 'Gangajamuna',
      'Jwalamukhi', 'Khaniyabas', 'Netrawati Dabjong', 'Rubee Valley', 'Siddhalek',
      'Thakre', 'Tripura Sundari',
    ],
    'Dolakha': [
      'Bhimeshwar', 'Jiri', 'Baiteswor', 'Bigu', 'Gaurishankar', 'Kalinchok', 'Melung',
      'Sailung', 'Tamakoshi',
    ],
    'Kathmandu': [
      'Budhanilkantha', 'Chandragiri', 'Dakshinkali', 'Gokarneshwor',
      'Kageshwari Manohara', 'Kathmandu Metropolitan City', 'Kirtipur', 'Nagarjun',
      'Shankharapur', 'Tarakeshwor', 'Tokha',
    ],
    'Kavrepalanchok': [
      'Banepa', 'Dhulikhel', 'Mandandeupur', 'Namobuddha', 'Panauti', 'Panchkhal',
      'Bethanchowk', 'Bhumlu', 'Chaurideurali', 'Khanikhola', 'Mahabharat', 'Roshi',
      'Temal',
    ],
    'Lalitpur': [
      'Godawari', 'Lalitpur Metropolitan City', 'Mahalaxmi', 'Bagmati', 'Konjyosom',
      'Mahankal',
    ],
    'Makwanpur': [
      'Hetauda Sub-Metropolitan', 'Thaha', 'Bagmati', 'Bakaiya', 'Bhimphedi',
      'Indrasarowar', 'Kailash', 'Makawanpurgadhi', 'Manahari', 'Raksirang',
    ],
    'Nuwakot': [
      'Belkotgadhi', 'Bidur', 'Dupcheshwar', 'Kakani', 'Kispang', 'Likhu', 'Myagang',
      'Panchakanya', 'Shivapuri', 'Suryagadhi', 'Tadi', 'Tarkeshwar',
    ],
    'Ramechhap': [
      'Manthali', 'Ramechhap', 'Doramba Sailung', 'Gokulganga', 'Khandadevi',
      'Likhu Tamakoshi', 'Sunapati', 'Umakunda',
    ],
    'Rasuwa': [
      'Gosaikunda', 'Kalika', 'Naukunda', 'Parbatikunda', 'Uttargaya',
    ],
    'Sindhuli': [
      'Dudhauli', 'Kamalamai', 'Fikkal', 'Ghyanglekh', 'Golanjor', 'Hariharpurgadhi',
      'Marin', 'Sunkoshi', 'Tinpatan',
    ],
    'Sindhupalchok': [
      'Barhabise', 'Chautara Sangachokgadhi', 'Melamchi', 'Balefi', 'Bhotekoshi',
      'Helambu', 'Indrawati', 'Jugal', 'Lisankhu Pakhar', 'Panchpokhari Thangpal',
      'Sunkoshi', 'Tripurasundari',
    ],
    'Baglung': [
      'Baglung', 'Dhorpatan', 'Galkot', 'Jaimini', 'Badigad', 'Bareng', 'Kathekhola',
      'Nisikhola', 'Tamankhola', 'Tarakhola',
    ],
    'Gorkha': [
      'Gorkha', 'Palungtar', 'Aarughat', 'Ajirkot', 'Bhimsen Thapa', 'Chumnubri',
      'Dharche', 'Gandaki', 'Sahid Lakhan', 'Siranchok', 'Barpak Sulikot',
    ],
    'Kaski': [
      'Pokhara Metropolitan City', 'Annapurna', 'Machhapuchhre', 'Madi', 'Rupa',
    ],
    'Lamjung': [
      'Besisahar', 'Madhya Nepal', 'Rainas', 'Sundarbazar', 'Dordi', 'Dudhpokhari',
      'Kwhlosothar', 'Marsyangdi',
    ],
    'Manang': [
      'Chame', 'Disyang', 'Narpa Bhumi', 'Nason',
    ],
    'Mustang': [
      'Baragung Muktikshetra', 'Gharpajhong', 'Lomanthang', 'Thasang', 'Dalome',
    ],
    'Myagdi': [
      'Beni', 'Annapurna', 'Dhaulagiri', 'Malika', 'Mangala', 'Raghuganga',
    ],
    'Nawalpur': [
      'Devchuli', 'Gaindakot', 'Kawasoti', 'Madhyabindu', 'Baidikali', 'Binayi Tribeni',
      'Bulingtar', 'Hupsekot',
    ],
    'Parbat': [
      'Kushma', 'Phalewas', 'Bihadi', 'Jaljala', 'Mahashila', 'Modi', 'Paiyun',
    ],
    'Syangja': [
      'Chapakot', 'Galyang', 'Putalibazar', 'Waling', 'Andhikhola', 'Arjun Chaupari',
      'Biruwa', 'Fedikhola', 'Harinas', 'Kaligandaki', 'Bhirkot',
    ],
    'Tanahu': [
      'Bhanu', 'Bhimad', 'Byas', 'Shuklagandaki', 'Anbukhaireni', 'Bandipur', 'Devghat',
      'Ghiring', 'Myagde', 'Rishing',
    ],
    'Arghakhanchi': [
      'Bhumikasthan', 'Sandhikharka', 'Sitganga', 'Chhatradev', 'Malarani', 'Panini',
    ],
    'Banke': [
      'Kohalpur', 'Nepalgunj Sub-Metropolitan', 'Baijanath', 'Duduwa', 'Janaki',
      'Khajura', 'Narainapur', 'Rapti Sonari',
    ],
    'Bardiya': [
      'Bansgadhi', 'Barbardiya', 'Gulariya', 'Madhuwan', 'Rajapur', 'Thakurbaba',
      'Badhaiyatal', 'Geruwa',
    ],
    'Dang': [
      'Ghorahi Sub-Metropolitan', 'Lamahi', 'Tulsipur Sub-Metropolitan', 'Babai',
      'Bangalachuli', 'Dangisharan', 'Gadhawa', 'Rajpur', 'Rapti', 'Shantinagar',
    ],
    'East Rukum': [
      'Bhume', 'Putha Uttarganga', 'Sisne',
    ],
    'Gulmi': [
      'Musikot', 'Resunga', 'Chandrakot', 'Chhatrakot', 'Dhurkot', 'Gulmidarbar', 'Isma',
      'Kaligandaki', 'Madane', 'Malika', 'Ruru', 'Satyawati',
    ],
    'Kapilvastu': [
      'Banganga', 'Buddhabhumi', 'Kapilvastu', 'Krishnanagar', 'Maharajgunj', 'Shivaraj',
      'Bijayanagar', 'Mayadevi', 'Suddhodhan', 'Yasodhara',
    ],
    'Nawalparasi (West)': [
      'Bardaghat', 'Ramgram', 'Sunwal', 'Palhinandan', 'Pratappur', 'Sarawal', 'Susta',
    ],
    'Palpa': [
      'Rampur', 'Tansen', 'Bagnaskali', 'Mathagadhi', 'Nisdi', 'Purbakhola',
      'Rainadevi Chhahara', 'Rambha', 'Ribdikot', 'Tinau',
    ],
    'Pyuthan': [
      'Pyuthan', 'Swargadwari', 'Gaumukhi', 'Jhimruk', 'Mallarani', 'Mandavi',
      'Naubahini', 'Sarumarani', 'Airawati',
    ],
    'Rolpa': [
      'Rolpa', 'Duikholi', 'Gangadev', 'Lungri', 'Madi', 'Runtigadhi', 'Sukidaha',
      'Sunchhahari', 'Suribang', 'Thabang',
    ],
    'Rupandehi': [
      'Butwal Sub-Metropolitan', 'Devdaha', 'Lumbini Sanskritik', 'Sainamaina',
      'Siddharthanagar', 'Tilottama', 'Gaidahawa', 'Kanchan', 'Kotahimai', 'Marchawari',
      'Mayadevi', 'Omsatiya', 'Rohini', 'Sammarimai', 'Siyari', 'Suddhodhan',
    ],
    'Dailekh': [
      'Aathbis', 'Chamunda Bindrasaini', 'Dullu', 'Narayan', 'Bhagawatimai', 'Bhairabi',
      'Dungeshwar', 'Gurans', 'Mahabu', 'Naumule', 'Thantikandh',
    ],
    'Dolpa': [
      'Thuli Bheri', 'Tripura Sundari', 'Chharka Tangsong', 'Dolpo Buddha', 'Jagadulla',
      'Kaike', 'Mudkechula', 'Shey Phoksundo',
    ],
    'Humla': [
      'Adanchuli', 'Chankheli', 'Kharpunath', 'Namkha', 'Sarkegad', 'Simkot', 'Tanjakot',
    ],
    'Jajarkot': [
      'Bhedabari', 'Chhedagad', 'Nalgad', 'Barekot', 'Junichande', 'Kuse', 'Shivalaya',
    ],
    'Jumla': [
      'Chandannath', 'Guthichaur', 'Hima', 'Kanakasundari', 'Patarasi', 'Sinja',
      'Tatopani', 'Tila',
    ],
    'Kalikot': [
      'Khandachakra', 'Raskot', 'Tilagufa', 'Mahawai', 'Narharinath', 'Pachaljharana',
      'Palata', 'Sanni Triveni', 'Shubha Kalika',
    ],
    'Mugu': [
      'Chhayanath Rara', 'Khatyad', 'Mugum Karmarong', 'Soru',
    ],
    'Salyan': [
      'Bagchaur', 'Bangad Kupinde', 'Sharada', 'Chhatreshwari', 'Darma', 'Dhorchaur',
      'Kalimati', 'Kapurkot', 'Kumakh', 'Tribeni',
    ],
    'Surkhet': [
      'Bheriganga', 'Birendranagar', 'Gurbhakot', 'Lekbeshi', 'Panchapuri', 'Barahatal',
      'Chaukune', 'Chingad', 'Simta',
    ],
    'West Rukum': [
      'Aathbiskot', 'Chaurjahari', 'Musikot', 'Banfikot', 'Sani Bheri', 'Tribeni',
    ],
    'Achham': [
      'Kamalbazar', 'Mangalsen', 'Panchadewal Binayak', 'Sanfebagar',
      'Bannigadhi Jayagadh', 'Chaurpati', 'Dhakari', 'Mellekh', 'Ramaroshan',
      'Turmakhand',
    ],
    'Baitadi': [
      'Dasharathchand', 'Melauli', 'Patan', 'Purchaudi', 'Dilasaini', 'Dogadakedar',
      'Pancheshwar', 'Purnachandi', 'Shivanath', 'Sigas', 'Surnaya',
    ],
    'Bajhang': [
      'Bungal', 'Jayaprithvi', 'Bithadchir', 'Chhabispathibhera', 'Durgathali',
      'Kedarsyu', 'Khaptadchhanna', 'Masta', 'Saipal', 'Surma', 'Talkot', 'Thalara',
    ],
    'Bajura': [
      'Badimalika', 'Budhinanda', 'Budhiganga', 'Gaumul', 'Himali', 'Jagannath',
      'Khaptad Chhededaha', 'Swamikartik Khapar', 'Tribeni',
    ],
    'Dadeldhura': [
      'Amargadhi', 'Parshuram', 'Ajaymeru', 'Alital', 'Bhagawatikot', 'Ganyapdhura',
      'Navadurga',
    ],
    'Darchula': [
      'Mahakali', 'Shailyashikhar', 'Apihimal', 'Byas', 'Dunhu', 'Lekam', 'Malikarjun',
      'Marma', 'Naugad',
    ],
    'Doti': [
      'Dipayal Silgadhi', 'Shikhar', 'Adharsh', 'Badikedar', 'Bogatan Funsil', 'Jorayal',
      'K.I. Singh', 'Purbichauki', 'Sayal',
    ],
    'Kailali': [
      'Bhajani', 'Dhangadhi Sub-Metropolitan', 'Gauriganga', 'Ghodaghodi', 'Godawari',
      'Lamki Chuha', 'Tikapur', 'Bardgoriya', 'Chure', 'Janaki', 'Joshipur', 'Kailari',
      'Mohanyal',
    ],
    'Kanchanpur': [
      'Bedkot', 'Belauri', 'Bhimdatta', 'Krishnapur', 'Mahakali', 'Punarbas',
      'Shuklaphanta', 'Beldandi', 'Laljhadi',
    ],
  };

  static List<String> districtsFor(String? province) {
    if (province == null || province.isEmpty || province == 'all') {
      return districtsByProvince.values.expand((d) => d).toList()..sort();
    }
    final key = districtsByProvince.keys.firstWhere(
      (k) => k.toLowerCase() == province.trim().toLowerCase(),
      orElse: () => '',
    );
    if (key.isNotEmpty) {
      return districtsByProvince[key]!;
    }
    return [];
  }

  static List<String> get allDistricts =>
      districtsByProvince.values.expand((d) => d).toList()..sort();

  static String provinceOf(String? district) {
    if (district == null || district.trim().isEmpty) return '';
    final target = district.trim().toLowerCase();
    final targetAlpha = target.replaceAll(RegExp(r'[^a-z]'), '');
    for (final entry in districtsByProvince.entries) {
      if (entry.value.any((d) =>
          d.toLowerCase() == target ||
          (targetAlpha.isNotEmpty &&
              d.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '') == targetAlpha))) {
        return entry.key;
      }
    }
    return '';
  }

  /// Returns sorted Palikas for the given district, deduplicated case-insensitively
  /// (preserving canonical Title-Case geodata names over ALL-CAPS OCR variants).
  static List<String> palikasFor(String? district, {List<String>? extraPalikas}) {
    final byLower = <String, String>{};
    void addCanonical(String raw) {
      final clean = raw.trim();
      if (clean.isEmpty) return;
      byLower.putIfAbsent(clean.toLowerCase(), () => clean);
    }

    if (district == null || district.trim().isEmpty || district == 'all') {
      for (final list in palikasByDistrict.values) {
        for (final p in list) {
          addCanonical(p);
        }
      }
    } else {
      final target = district.trim().toLowerCase();
      final targetAlpha = target.replaceAll(RegExp(r'[^a-z]'), '');
      final key = palikasByDistrict.keys.firstWhere(
        (k) =>
            k.toLowerCase() == target ||
            (targetAlpha.isNotEmpty &&
                k.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '') == targetAlpha),
        orElse: () => '',
      );
      if (key.isNotEmpty) {
        for (final p in palikasByDistrict[key]!) {
          addCanonical(p);
        }
      }
    }
    if (extraPalikas != null) {
      for (final p in extraPalikas) {
        addCanonical(p);
      }
    }
    final sorted = byLower.values.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return sorted.isNotEmpty ? sorted : ['Palika Center', 'Ward 01', 'Ward 02', 'Ward 03'];
  }

  /// Normalizes a handwritten or truncated OCR municipality/Palika name against
  /// [palikasByDistrict] (exact, prefix for 15-box truncation, or 1-2 char fuzzy match).
  static String normalizeMunicipality(String? raw, {String? district}) {
    if (raw == null) return '';
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed.toLowerCase() == 'null') return '';
    final clean = trimmed.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toLowerCase();
    if (clean.isEmpty) return trimmed;

    int editDistance(String a, String b) {
      if (a == b) return 0;
      if (a.isEmpty) return b.length;
      if (b.isEmpty) return a.length;
      var prev = List<int>.generate(b.length + 1, (j) => j);
      for (int i = 1; i <= a.length; i++) {
        final curr = List<int>.filled(b.length + 1, 0);
        curr[0] = i;
        for (int j = 1; j <= b.length; j++) {
          final cost = a[i - 1] == b[j - 1] ? 0 : 1;
          final del = prev[j] + 1;
          final ins = curr[j - 1] + 1;
          final sub = prev[j - 1] + cost;
          curr[j] = del < ins ? (del < sub ? del : sub) : (ins < sub ? ins : sub);
        }
        prev = curr;
      }
      return prev[b.length];
    }

    String? matchInPool(Iterable<String> pool) {
      // 1. Exact alphanumeric match
      for (final p in pool) {
        final pClean = p.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toLowerCase();
        if (pClean == clean) return p;
      }
      // 2. Prefix match (handles 15-box truncation like "KAGESHWARI MANO" -> "Kageshwari Manohara"
      //    and "KATHMANDU" -> "Kathmandu Metropolitan City")
      if (clean.length >= 5) {
        final prefixMatches = <String>[];
        for (final p in pool) {
          final pClean = p.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toLowerCase();
          if (pClean.startsWith(clean)) prefixMatches.add(p);
        }
        if (prefixMatches.length == 1) return prefixMatches.first;
      }
      // 3. 1-2 character Levenshtein match for handwriting slips
      if (clean.length >= 5) {
        String? best;
        int bestDist = 99;
        final maxAllowed = clean.length >= 8 ? 2 : 1;
        for (final p in pool) {
          final pClean = p.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toLowerCase();
          final d = editDistance(clean, pClean);
          if (d <= maxAllowed && d < bestDist) {
            bestDist = d;
            best = p;
          }
        }
        if (best != null) return best;
      }
      return null;
    }

    if (district != null && district.trim().isNotEmpty) {
      final dTarget = district.trim().toLowerCase();
      final dAlpha = dTarget.replaceAll(RegExp(r'[^a-z]'), '');
      final key = palikasByDistrict.keys.firstWhere(
        (k) =>
            k.toLowerCase() == dTarget ||
            (dAlpha.isNotEmpty &&
                k.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '') == dAlpha),
        orElse: () => '',
      );
      if (key.isNotEmpty) {
        final matched = matchInPool(palikasByDistrict[key]!);
        // When district is recognized, do NOT cross-match to an unrelated palika from another district.
        return matched ?? trimmed;
      }
    }
    return matchInPool(allPalikas) ?? trimmed;
  }

  static List<String> get allPalikas =>
      palikasByDistrict.values.expand((p) => p).toSet().toList()..sort();
}
