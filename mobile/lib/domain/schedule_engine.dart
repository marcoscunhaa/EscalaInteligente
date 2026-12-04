import 'package:sqflite/sqflite.dart';
class ScheduleEngine {
  static DateTime mondayOf(DateTime d)=>DateTime(d.year,d.month,d.day).subtract(Duration(days:d.weekday-1));
  static String iso(DateTime d)=>d.toIso8601String().substring(0,10);
  static DateTime? sixDayViolation(List<String> dates){
    final set=dates.map(DateTime.parse).toSet(); if(set.isEmpty)return null;
    var cursor=set.reduce((a,b)=>a.isBefore(b)?a:b).subtract(const Duration(days:5));
    final end=set.reduce((a,b)=>a.isAfter(b)?a:b); var run=0;
    while(!cursor.isAfter(end)){if(set.contains(cursor)){run++;if(run>=6)return cursor;}else{run=0;}cursor=cursor.add(const Duration(days:1));}
    return null;
  }
  static Future<List<String>> generate(Database db,DateTime monday,Set<int> openDays) async {
    if(openDays.length<5)throw StateError('A loja precisa funcionar em pelo menos cinco dias.');
    final people=await db.query('employees',where:'active=1',orderBy:'store,name');
    if(people.isEmpty)throw StateError('Cadastre funcionários antes de gerar a escala.');
    final warnings=<String>[];
    await db.transaction((tx)async{
      for(var index=0;index<people.length;index++){
        final e=people[index];final id=e['id'] as int;final available=openDays.toList()..sort();
        final rotation=(index*2+monday.difference(DateTime(2024,1,1)).inDays~/7)%available.length;
        final rotated=[...available.skip(rotation),...available.take(rotation)];final work=rotated.take(5).toSet();
        final candidates=List.generate(7,(i)=>monday.add(Duration(days:i))).where((d)=>work.contains(d.weekday-1)).map(iso).toList();
        final previous=await tx.query('assignments',columns:['work_date'],where:'employee_id=? AND worked=1 AND (work_date < ? OR work_date > ?)',whereArgs:[id,iso(monday),iso(monday.add(const Duration(days:6)))]);
        final prior=previous.map((r)=>r['work_date'] as String).toList();
        if(sixDayViolation([...prior,...candidates])!=null){warnings.add((e['name'] as String)+' não possui combinação segura nesta semana; escala anterior preservada.');continue;}
        await tx.delete('assignments',where:'employee_id=? AND work_date BETWEEN ? AND ?',whereArgs:[id,iso(monday),iso(monday.add(const Duration(days:6)))]);
        for(var i=0;i<7;i++){final d=monday.add(Duration(days:i));await tx.insert('assignments',{'employee_id':id,'work_date':iso(d),'worked':candidates.contains(iso(d))?1:0},conflictAlgorithm:ConflictAlgorithm.replace);}
        int mins(String? a,String? b){if(a==null||b==null)return 0;int m(String s)=>int.parse(s.substring(0,2))*60+int.parse(s.substring(3,5));return m(b)-m(a);}
        final hours=(mins(e['shift1_start'] as String?,e['shift1_end'] as String?)+mins(e['shift2_start'] as String?,e['shift2_end'] as String?))*5/60;
        final target=(e['target_hours'] as num).toDouble();if((hours-target).abs()>0.01)warnings.add((e['name'] as String)+': '+hours.toStringAsFixed(1)+'h calculadas; meta '+target.toStringAsFixed(1)+'h.');
      }
    });
    return warnings;
  }
  static Future<String?> swap(Database db,int a,int b,DateTime date)async{
    if(a==b)return 'Selecione duas pessoas diferentes.';
    return db.transaction((tx)async{
      final people=await tx.query('employees',where:'id IN (?,?)',whereArgs:[a,b]);
      if(people.length!=2)return 'Funcionário não encontrado.';
      if(people[0]['store']!=people[1]['store'])return 'A troca só pode ocorrer entre pessoas da mesma loja.';
      final day=iso(date);final rows=await tx.query('assignments',where:'employee_id IN (?,?) AND work_date=?',whereArgs:[a,b,day]);
      if(rows.length!=2)return 'Gere a escala da semana antes da troca.';
      final wa=rows.firstWhere((r)=>r['employee_id']==a)['worked'] as int;final wb=rows.firstWhere((r)=>r['employee_id']==b)['worked'] as int;
      if(wa==wb)return 'Um funcionário precisa trabalhar e o outro estar de folga.';
      await tx.update('assignments',{'worked':wb},where:'employee_id=? AND work_date=?',whereArgs:[a,day]);
      await tx.update('assignments',{'worked':wa},where:'employee_id=? AND work_date=?',whereArgs:[b,day]);
      for(final id in [a,b]){
        final monday=mondayOf(date),sunday=monday.add(const Duration(days:6));
        final week=await tx.query('assignments',columns:['work_date'],where:'employee_id=? AND work_date BETWEEN ? AND ? AND worked=1',whereArgs:[id,iso(monday),iso(sunday)]);
        final all=await tx.query('assignments',columns:['work_date'],where:'employee_id=? AND worked=1',whereArgs:[id]);
        if(week.length!=5||sixDayViolation(all.map((r)=>r['work_date'] as String).toList())!=null){
          await tx.update('assignments',{'worked':wa},where:'employee_id=? AND work_date=?',whereArgs:[a,day]);
          await tx.update('assignments',{'worked':wb},where:'employee_id=? AND work_date=?',whereArgs:[b,day]);
          return 'Troca bloqueada: quebraria o 5×2 ou criaria seis dias consecutivos.';
        }
      }
      return null;
    });
  }
}
