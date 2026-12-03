import 'package:firefly/Pages/SettingsPage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:firefly/Pages/ChatPage.dart';

class Homescreen extends StatefulWidget {
  const Homescreen({super.key});

  @override
  State<Homescreen> createState() => _HomescreenState();
}

class _HomescreenState extends State<Homescreen>
    with SingleTickerProviderStateMixin {
  late TabController _controller;
  final _search = TextEditingController();
  bool _searching = false;
  String _q = '';

  @override
  void initState() {
    super.initState();
    _controller = TabController(
      length: 2,
      vsync: this,
      initialIndex: 0,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: _searching
            ? TextField(
          controller: _search,
          autofocus: true,
          onChanged: (v) => setState(() => _q = v),
          decoration: const InputDecoration(
            hintText: "Search chats",
            border: InputBorder.none,
            filled: false,
          ),
        )
            : Text(
          "Firefly",
          style: TextStyle(
            fontSize: 18,
            color: colors.primary,
          ),
        ),
        actions: [
          IconButton(
            onPressed: () {
              setState(() {
                _searching = !_searching;
                if (!_searching) {
                  _search.clear();
                  _q = '';
                } else {
                  _controller.animateTo(0);
                }
              });
            },
            icon: Icon(_searching ? Icons.close : Icons.search),
          ),
        ],
        bottom: TabBar(
          controller: _controller,
          indicatorColor: colors.primary,
          labelColor: colors.primary,
          unselectedLabelColor: colors.onSurface,
          tabs: const [
            Tab(text: "CHATS"),
            Tab(icon: Icon(Icons.settings)),
          ],
        ),
      ),
      body: TabBarView(
        controller: _controller,
        children: [
          ChatPage(query: _q),
          const SettingsPage(),
        ],
      ),
    );
  }
}
