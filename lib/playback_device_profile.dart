/// Conservative, locally determined cache profiles. These are cache targets,
/// not total decoder memory limits. No device identifiers leave the client.
class PlaybackDeviceProfile {
  final int cacheMiB;
  final bool preferCompatibility;
  final String label;
  const PlaybackDeviceProfile(this.cacheMiB,this.preferCompatibility,this.label);
  static PlaybackDeviceProfile choose({required bool tv, required bool lowRam,
      required int ramMiB, required bool emulator, bool memoryPressure=false}) {
    if(emulator || lowRam || (ramMiB>0&&ramMiB<=2048))
      return const PlaybackDeviceProfile(16,true,'Constrained');
    if(memoryPressure)return const PlaybackDeviceProfile(16,false,'Memory pressure');
    if(tv)return PlaybackDeviceProfile(ramMiB>=3072?32:16,false,'TV');
    return PlaybackDeviceProfile(ramMiB>=6144?64:32,false,'Mobile');
  }
}
