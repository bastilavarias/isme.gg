import 'package:flutter/material.dart';
import 'package:ismegg/engine.dart';
import 'desktop_style.dart';

class BrowseFilters {
  final Set<String> genres;
  final String format,year,order,collection;
  const BrowseFilters({this.genres=const {},this.format='All',this.year='All',
    this.order='Default',this.collection='All'});
  BrowseFilters copyWith({Set<String>? genres,String? format,String? year,String? order,String? collection})=>
    BrowseFilters(genres:genres??this.genres,format:format??this.format,year:year??this.year,
      order:order??this.order,collection:collection??this.collection);
  List<Movie> apply(List<Movie> source,{Set<String> filipino=const {},Set<String> korean=const {},Set<String> anime=const {},String? regionalLabel,Set<String> regionalIds=const {}}){
    final result=source.where((m){
      final tags=m.genre.split(',').map((s)=>s.trim().toLowerCase()).toSet();
      return (format=='All'||(format=='Movies'&&!m.episodic)||(format=='Series'&&m.episodic))&&
        (year=='All'||m.year.startsWith(year))&&
        (collection=='All'||(regionalLabel!=null&&collection==regionalLabel&&regionalIds.contains(m.id))||
          (regionalLabel==null&&collection=='Filipino'&&filipino.contains(m.id))||
          (regionalLabel==null&&collection=='Korean'&&korean.contains(m.id))||(collection=='Anime'&&anime.contains(m.id)))&&
        genres.every((g)=>tags.contains(g.toLowerCase()));
    }).toList();
    if(order=='Title')result.sort((a,b)=>a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    if(order=='Newest')result.sort((a,b)=>b.year.compareTo(a.year));
    if(order=='IMDb rating')result.sort((a,b)=>(double.tryParse(b.rating)??0).compareTo(double.tryParse(a.rating)??0));
    return result;
  }
}

class DesktopSearchFilters extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focus;
  final ValueChanged<String> onQuery;
  final BrowseFilters filters;
  final ValueChanged<BrowseFilters> onChange;
  final List<Movie> available;
  final List<String> collections;
  const DesktopSearchFilters({super.key,required this.controller,required this.focus,
    required this.onQuery,required this.filters,required this.onChange,required this.available,this.collections=const ['All','Filipino','Korean','Anime']});

  Widget field(String label,Widget input)=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Text(label,style:const TextStyle(fontWeight:FontWeight.w600,fontSize:14)),
    const SizedBox(height:5),input,
  ]);
  Widget dropdown(String value,List<String> options,ValueChanged<String> change)=>DropdownButtonFormField<String>(
    key:ValueKey('${options.first}:${options.last}:$value'),
    initialValue:value,items:options.map((s)=>DropdownMenuItem(value:s,child:Text(s,
      style:const TextStyle(fontSize:14),overflow:TextOverflow.ellipsis))).toList(),
    isExpanded:true,onChanged:(s){if(s!=null)change(s);});
  @override Widget build(BuildContext context){
    final genres=<String>{...filters.genres};
    final years=<String>{if(filters.year!='All')filters.year};
    for(final m in available){
      genres.addAll(m.genre.split(',').map((g)=>g.trim()).where((g)=>g.isNotEmpty));
      final y=RegExp(r'^\d{4}').firstMatch(m.year)?.group(0);
      if(y!=null)years.add(y);
    }
    final sorted=genres.toList()..sort();
    final sortedYears=years.toList()..sort((a,b)=>b.compareTo(a));
    return Padding(padding:const EdgeInsets.fromLTRB(24,18,24,12),
      child:LayoutBuilder(builder:(context,box){
        final columns=box.maxWidth>=1000?3:box.maxWidth>=440?2:1;
        final width=(box.maxWidth-(columns-1)*12)/columns;
        final fields=[
          field('Title',TextField(controller:controller,focusNode:focus,onChanged:onQuery,
            style:const TextStyle(fontSize:14),decoration:InputDecoration(hintText:'Search titles',
              prefixIcon:const Icon(Icons.search,size:18),suffixIcon:controller.text.isEmpty?null:
                IconButton(tooltip:'Clear search',onPressed:(){controller.clear();onQuery('');},icon:const Icon(Icons.close,size:16))))),
          field('Genres',_GenreMenu(genres:sorted,selected:filters.genres,
            onChanged:(v)=>onChange(filters.copyWith(genres:v)))),
          field('Year',dropdown(filters.year,['All',...sortedYears],(v)=>onChange(filters.copyWith(year:v)))),
          field('Format',dropdown(filters.format,['All','Movies','Series'],(v)=>onChange(filters.copyWith(format:v)))),
          field('Collection',dropdown(collections.contains(filters.collection)?filters.collection:'All',collections,(v)=>onChange(filters.copyWith(collection:v)))),
          field('Sort',dropdown(filters.order,['Default','Title','Newest','IMDb rating'],(v)=>onChange(filters.copyWith(order:v)))),
        ];
        return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Text('Search',style:TextStyle(fontSize:30,fontWeight:FontWeight.w700)),
          const SizedBox(height:20),
          Wrap(spacing:12,runSpacing:16,children:[for(final f in fields)SizedBox(width:width,child:f)]),
          const SizedBox(height:10),
          Wrap(spacing:6,runSpacing:4,crossAxisAlignment:WrapCrossAlignment.center,children:[
            for(final g in filters.genres)InputChip(label:Text(g),onDeleted:()=>onChange(filters.copyWith(genres:{...filters.genres}..remove(g)))),
            if(filters.year!='All')InputChip(label:Text(filters.year),onDeleted:()=>onChange(filters.copyWith(year:'All'))),
            if(filters.format!='All')InputChip(label:Text(filters.format),onDeleted:()=>onChange(filters.copyWith(format:'All'))),
            if(filters.collection!='All')InputChip(label:Text(filters.collection),onDeleted:()=>onChange(filters.copyWith(collection:'All'))),
            if(filters.order!='Default')InputChip(label:Text(filters.order),onDeleted:()=>onChange(filters.copyWith(order:'Default'))),
            TextButton(onPressed:()=>onChange(const BrowseFilters()),child:const Text('Reset filters')),
            const Text('Filters apply to loaded catalog results.',style:TextStyle(color:DesktopStyle.muted,fontSize:12)),
          ]),
        ]);
      }));
  }
}

class _GenreMenu extends StatefulWidget {
  final List<String> genres;
  final Set<String> selected;
  final ValueChanged<Set<String>> onChanged;
  const _GenreMenu({required this.genres,required this.selected,required this.onChanged});
  @override State<_GenreMenu> createState()=>_GenreMenuState();
}
class _GenreMenuState extends State<_GenreMenu>{
  final menu=MenuController();
  String query='';
  @override Widget build(BuildContext context)=>MenuAnchor(controller:menu,
    menuChildren:[SizedBox(width:230,height:270,child:Column(children:[
      Padding(padding:const EdgeInsets.all(8),child:TextField(autofocus:true,
        onChanged:(s)=>setState(()=>query=s),decoration:const InputDecoration(hintText:'Find genre'))),
      Expanded(child:ListView(children:[
        for(final genre in widget.genres.where((g)=>g.toLowerCase().contains(query.toLowerCase())))
          CheckboxListTile(dense:true,value:widget.selected.contains(genre),title:Text(genre,style:const TextStyle(fontSize:14)),
            onChanged:(v){final next={...widget.selected};if(v==true){next.add(genre);}else{next.remove(genre);}widget.onChanged(next);}),
        if(widget.genres.isEmpty)const Padding(padding:EdgeInsets.all(12),child:Text('No genre data loaded.')),
      ])),
    ]))],
    builder:(context,controller,child)=>OutlinedButton(
      style:OutlinedButton.styleFrom(backgroundColor:DesktopStyle.control,
        alignment:Alignment.centerLeft,side:BorderSide.none,padding:const EdgeInsets.symmetric(horizontal:12)),
      onPressed:(){if(controller.isOpen){controller.close();}else{setState(()=>query='');controller.open();}},
      child:Row(children:[Expanded(child:Text(widget.selected.isEmpty?'All genres':widget.selected.join(', '),
        maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:14))),const Icon(Icons.expand_more,size:18)])));
}
