import 'package:flutter/material.dart';

void main() => runApp(const TodoApp());

class TodoApp extends StatelessWidget {
  const TodoApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: '待辦事項管理',
    theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
    home: const TodoPage(),
  );
}

class Task {
  Task(this.title);
  final String title;
  bool done = false;
}

class TodoPage extends StatefulWidget {
  const TodoPage({super.key});
  @override
  State<TodoPage> createState() => _TodoPageState();
}

class _TodoPageState extends State<TodoPage> {
  final controller = TextEditingController();
  final tasks = <Task>[Task('完成 Flutter 環境測試'), Task('建立第一個 App')];
  void addTask() {
    final title = controller.text.trim();
    if (title.isEmpty) return;
    setState(() => tasks.add(Task(title)));
    controller.clear();
  }
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    final done = tasks.where((task) => task.done).length;
    final progress = tasks.isEmpty ? 0.0 : done / tasks.length;
    return Scaffold(
      appBar: AppBar(title: const Text('我的待辦事項')),
      body: Center(child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Padding(padding: const EdgeInsets.all(20), child: Column(
          children: [
            Card(child: Padding(padding: const EdgeInsets.all(20), child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('任務進度', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 12),
                Text('全部 ${tasks.length} 項｜已完成 $done 項｜未完成 ${tasks.length - done} 項'),
                const SizedBox(height: 12),
                LinearProgressIndicator(value: progress),
                const SizedBox(height: 8),
                Text('${(progress * 100).round()}%'),
              ],
            ))),
            const SizedBox(height: 20),
            Row(children: [
              Expanded(child: TextField(controller: controller,
                decoration: const InputDecoration(labelText: '輸入待辦事項', border: OutlineInputBorder()),
                onSubmitted: (_) => addTask())),
              const SizedBox(width: 12),
              FilledButton.icon(onPressed: addTask, icon: const Icon(Icons.add), label: const Text('新增')),
            ]),
            const SizedBox(height: 16),
            Expanded(child: tasks.isEmpty ? const Center(child: Text('目前沒有待辦事項')) : ListView.builder(
              itemCount: tasks.length,
              itemBuilder: (context, index) {
                final task = tasks[index];
                return Card(child: ListTile(
                  leading: Checkbox(value: task.done, onChanged: (value) => setState(() => task.done = value ?? false)),
                  title: Text(task.title, style: TextStyle(decoration: task.done ? TextDecoration.lineThrough : null)),
                  trailing: IconButton(tooltip: '刪除', icon: const Icon(Icons.delete_outline), onPressed: () => setState(() => tasks.removeAt(index))),
                ));
              },
            )),
          ],
        )),
      )),
    );
  }
}
