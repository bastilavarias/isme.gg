import 'package:flutter/material.dart';
import 'engine.dart';
import 'platform_badge_icons.dart';
import 'platform_rail.dart';

/// Match exact names and aliases shared with the platform rail.
PlatformBrand? platformBrandForProvider(String provider) {
  final name=provider.trim().toLowerCase();
  for(final brand in PlatformBrand.brands.skip(1)){
    if(brand.name.toLowerCase()==name||brand.aliases.contains(name))return brand;
  }
  return null;
}

/// Decorative only: does not change card size, hit targets, or remote focus.
class PlatformPill extends StatelessWidget {
  final NativeEngine engine;
  final Movie movie;
  const PlatformPill({super.key,required this.engine,required this.movie});
  @override Widget build(BuildContext context)=>ValueListenableBuilder<int>(
    valueListenable:engine.providerRevision,
    builder:(_,revision,__)=>FutureBuilder<String?>(
      key:ValueKey('${movie.id}:$revision'),
      future:engine.providerFor(movie),
      builder:(_,snapshot){
        final provider=snapshot.data;
        if(provider==null||provider.isEmpty)return const SizedBox.shrink();
        return ProviderLogoPill(provider:provider,country:engine.providerCountry,tv:engine.tv);
      },
    ));
}

/// Reuses bundled platform artwork, so known badges need no image requests.
class ProviderLogoPill extends StatelessWidget {
  final String provider,country;
  final bool tv;
  const ProviderLogoPill({super.key,required this.provider,required this.country,required this.tv});
  @override Widget build(BuildContext context){
    // Suppress removed brands even when legacy provider caches return them.
    if(const {'iwant','iwanttfc','iwant tfc','viu','viu premium'}.contains(provider.trim().toLowerCase()))return const SizedBox.shrink();
    final brand=platformBrandForProvider(provider);
    final bytes=brand==null?null:bundledPlatformBadgeIcon(brand.key);
    final size=tv?22.0:19.0;
    Widget textFallback()=>Container(
      constraints:const BoxConstraints(maxWidth:99),
      padding:const EdgeInsets.symmetric(horizontal:6,vertical:2),
      decoration:BoxDecoration(color:const Color(0xCC101010),
        borderRadius:BorderRadius.circular(20),border:Border.all(color:const Color(0x44FFFFFF),width:.5)),
      child:Text(provider,maxLines:1,overflow:TextOverflow.ellipsis,
        style:const TextStyle(color:Colors.white,fontSize:9,fontWeight:FontWeight.w600,height:1.15)),
    );
    return IgnorePointer(child:Semantics(
      label:'Subscription availability in $country: $provider. Data from JustWatch via TMDB.',
      child:ExcludeSemantics(child:bytes==null||brand==null?textFallback():SizedBox.square(
        dimension:size,
        child:ClipRRect(
          borderRadius:BorderRadius.circular(5),
          child:Image.memory(bytes,width:size,height:size,fit:BoxFit.contain,
            excludeFromSemantics:true,
            errorBuilder:(_,__,___)=>FittedBox(fit:BoxFit.scaleDown,child:textFallback())),
        ),
      )),
    ));
  }
}
