import 'package:shared_preferences/shared_preferences.dart';
import 'library_store.dart';

/// Read the same per-title/episode keys as the existing desktop player.
class DesktopWatchProgress {
  final int position,duration;
  const DesktopWatchProgress({required this.position,required this.duration});
  bool get started=>position>0;
  double? get fraction=>started&&duration>0?(position/duration).clamp(0.0,1.0).toDouble():null;
  String get elapsed{
    final minutes=position~/60,hours=minutes~/60;
    if(hours>0)return '${hours}h ${minutes%60}m';
    if(minutes>0)return '${minutes}m';
    return '${position}s';
  }
  static DesktopWatchProgress read(SharedPreferences prefs,String movieId,String episode,{DesktopLibrary? library}){
    final store=library??DesktopLibrary.legacy(prefs);
    final suffix='$movieId:$episode';
    final position=store.getInt('desktop.resume.$suffix')??0;
    final duration=store.getInt('desktop.duration.$suffix')??0;
    return DesktopWatchProgress(position:position<0?0:position,duration:duration<0?0:duration);
  }
}
