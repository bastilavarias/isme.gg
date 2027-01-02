import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'releases/v0_2_0.dart';
import 'releases/v0_2_1.dart';
import 'releases/v0_3_0.dart';
import 'releases/v0_3_1.dart';
import 'releases/v0_3_2.dart';
import 'releases/v0_4_0.dart';
import 'releases/v0_4_1.dart';
import 'releases/v0_4_2.dart';
import 'releases/v0_4_3.dart';
import 'releases/v0_4_4.dart';
import 'releases/v0_4_5.dart';
import 'releases/v0_4_6.dart';
import 'releases/v0_4_7.dart';
import 'releases/v0_4_8.dart';
import 'releases/v0_4_9.dart';
import 'releases/v0_4_10.dart';
import 'releases/v0_5_0.dart';
import 'releases/v0_5_1.dart';
import 'releases/v0_5_2.dart';
import 'releases/v0_5_3.dart';
import 'releases/v0_5_4.dart';
import 'releases/v0_6_0.dart';
import 'releases/v0_6_1.dart';
import 'releases/v0_6_2.dart';
import 'releases/v0_6_3.dart';
import 'releases/v0_6_4.dart';
import 'releases/v0_7_0.dart';
import 'releases/v0_7_1.dart';
import 'releases/v2_0_1.dart';
import 'releases/v2_1_0.dart';
import 'releases/v2_1_1.dart';

typedef WhatsNewBuilder=Widget Function(SharedPreferences prefs,String version,
    bool upgraded,Future<void> Function() acknowledge);

/// Explicit version/build registration is required for every public release.
const Map<String,WhatsNewBuilder> whatsNewRegistry={
  '0.2.0+17':buildV020,
  '0.2.1+21':buildV021,
  '0.3.0+22':buildV030,
  '0.3.1+23':buildV031,
  '0.3.2+24':buildV032,
  '0.4.0+25':buildV040,
  '0.4.1+26':buildV041,
  '0.4.2+27':buildV042,
  '0.4.3+28':buildV043,
  '0.4.4+29':buildV044,
  '0.4.5+30':buildV045,
  '0.4.6+31':buildV046,
  '0.4.7+32':buildV047,
  '0.4.8+33':buildV048,
  '0.4.9+34':buildV049,
  '0.4.10+35':buildV0410,
  '0.5.0+36':buildV050,
  '0.5.1+37':buildV051,
  '0.5.2+38':buildV052,
  '0.5.3+39':buildV053,
  '0.5.4+40':buildV054,
  '0.6.0+41':buildV060,
  '0.6.1+42':buildV061,
  '0.6.2+43':buildV062,
  '0.6.3+44':buildV063,
  '0.6.4+45':buildV064,
  '0.7.0+46':buildV070,
  '0.7.1+47':buildV071,
  '2.0.1+18':buildV201,
  '2.1.0+19':buildV210,
  '2.1.1+20':buildV211,
};
