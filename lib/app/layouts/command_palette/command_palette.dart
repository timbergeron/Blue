import 'package:bluebubbles/app/components/avatars/contact_avatar_group_widget.dart';
import 'package:bluebubbles/app/layouts/conversation_view/pages/conversation_view.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:collection/collection.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

/// Blue's Ctrl+K command palette: one box to jump to any conversation or run
/// an action, Spotlight-style.
class OpenCommandPaletteIntent extends Intent {
  const OpenCommandPaletteIntent();
}

class OpenCommandPaletteAction extends Action<OpenCommandPaletteIntent> {
  OpenCommandPaletteAction(this.context);

  /// The home context, used to open chats and run the app's other actions.
  final BuildContext context;

  static bool _open = false;

  @override
  Object? invoke(covariant OpenCommandPaletteIntent intent) async {
    if (!ss.settings.finishedSetup.value || _open) return null;
    _open = true;
    try {
      await showGeneralDialog(
        context: Get.overlayContext ?? context,
        barrierDismissible: true,
        barrierLabel: "Close",
        barrierColor: Colors.black26,
        transitionDuration: const Duration(milliseconds: 120),
        pageBuilder: (_, __, ___) => CommandPalette(homeContext: context),
        transitionBuilder: (_, animation, __, child) => FadeTransition(
          opacity: animation,
          child: ScaleTransition(
            scale: Tween(begin: 0.98, end: 1.0).animate(animation),
            alignment: Alignment.topCenter,
            child: child,
          ),
        ),
      );
    } finally {
      _open = false;
    }
    return null;
  }
}

/// Jump to where the user left off in the open conversation (Ctrl+J).
class JumpToFirstUnreadIntent extends Intent {
  const JumpToFirstUnreadIntent();
}

class JumpToFirstUnreadAction extends Action<JumpToFirstUnreadIntent> {
  @override
  Object? invoke(covariant JumpToFirstUnreadIntent intent) async {
    await cm.activeChat?.controller?.jumpToFirstUnread?.call();
    return null;
  }
}

/// Open the Nth conversation in the sidebar (Ctrl+1 through Ctrl+9), like
/// Cmd+1..9 in Mac Messages. Pinned chats come first, then the most recent.
class OpenChatAtIndexIntent extends Intent {
  const OpenChatAtIndexIntent(this.index);

  final int index;
}

class OpenChatAtIndexAction extends Action<OpenChatAtIndexIntent> {
  OpenChatAtIndexAction(this.context);

  final BuildContext context;

  @override
  Object? invoke(covariant OpenChatAtIndexIntent intent) {
    if (!ss.settings.finishedSetup.value) return null;
    final visible = chats.chats.archivedHelper(false).unknownSendersHelper(false);
    if (intent.index >= visible.length) return null;
    final chat = visible[intent.index];
    final active = cm.activeChat;
    if (active?.chat.guid == chat.guid) {
      active?.controller?.focusNode.requestFocus();
      return null;
    }
    ns.pushAndRemoveUntil(context, ConversationView(chat: chat), (route) => route.isFirst);
    return null;
  }
}

class _PaletteItem {
  _PaletteItem({required this.title, this.subtitle, this.icon, this.chat, required this.run, this.keywords = ""});

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Chat? chat;
  final String keywords;
  final VoidCallback run;
}

class CommandPalette extends StatefulWidget {
  const CommandPalette({super.key, required this.homeContext});

  final BuildContext homeContext;

  @override
  State<CommandPalette> createState() => _CommandPaletteState();
}

class _CommandPaletteState extends State<CommandPalette> {
  static const int _maxResults = 50;

  final TextEditingController _query = TextEditingController();
  final FocusNode _focus = FocusNode();
  final ScrollController _scroll = ScrollController();
  int _selected = 0;
  List<_PaletteItem> _results = [];

  BuildContext get home => widget.homeContext;

  List<_PaletteItem> get _actions {
    final active = cm.activeChat?.controller;
    return [
      _PaletteItem(
        title: "New Message",
        subtitle: "Ctrl+N",
        icon: CupertinoIcons.square_pencil,
        keywords: "compose create start chat conversation",
        run: () => OpenNewChatCreatorAction(home).invoke(const OpenNewChatCreatorIntent()),
      ),
      _PaletteItem(
        title: "Search Messages",
        subtitle: "Ctrl+F",
        icon: CupertinoIcons.search,
        keywords: "find look",
        run: () => OpenSearchAction(home).invoke(const OpenSearchIntent()),
      ),
      if (active?.jumpToFirstUnread != null)
        _PaletteItem(
          title: "Jump to First Unread",
          subtitle: "Ctrl+J",
          icon: CupertinoIcons.arrow_up_circle,
          keywords: "catch up new unread scroll",
          run: () => active!.jumpToFirstUnread!.call(),
        ),
      if (active != null)
        _PaletteItem(
          title: "Conversation Details",
          subtitle: "Ctrl+I",
          icon: CupertinoIcons.info_circle,
          keywords: "info people participants media",
          run: () => OpenChatDetailsAction(home, active.chat).invoke(const OpenChatDetailsIntent()),
        ),
      _PaletteItem(
        title: "Settings",
        subtitle: "Ctrl+,",
        icon: CupertinoIcons.gear,
        keywords: "preferences options",
        run: () => OpenSettingsAction(home).invoke(const OpenSettingsIntent()),
      ),
      _PaletteItem(
        title: "Sync Messages",
        subtitle: "Ctrl+G",
        icon: CupertinoIcons.arrow_2_circlepath,
        keywords: "refresh update fetch",
        run: () => StartIncrementalSyncAction().invoke(const StartIncrementalSyncIntent()),
      ),
    ];
  }

  _PaletteItem _chatItem(Chat chat) {
    final people = chat.participants.map((h) => h.displayName).where((n) => n.isNotEmpty).toList();
    final title = chat.properTitle;
    return _PaletteItem(
      title: title,
      subtitle: chat.isGroup ? people.join(", ") : (people.firstOrNull == title ? null : people.firstOrNull),
      chat: chat,
      keywords: [
        ...people,
        ...chat.participants.map((h) => h.address),
      ].join(" "),
      run: () {
        // Already open: just put the cursor in its composer.
        final active = cm.activeChat;
        if (active?.chat.guid == chat.guid && active?.controller != null) {
          active!.controller!.focusNode.requestFocus();
          return;
        }
        ns.pushAndRemoveUntil(home, ConversationView(chat: chat), (route) => route.isFirst);
      },
    );
  }

  /// Every query word must appear in the title or keywords. Title prefix
  /// matches rank first, then title matches, then anything else.
  int? _score(_PaletteItem item, List<String> words) {
    final title = item.title.toLowerCase();
    final haystack = "$title ${item.keywords.toLowerCase()}";
    if (!words.every(haystack.contains)) return null;
    if (title.startsWith(words.first)) return 0;
    if (title.split(RegExp(r"\s+")).any((w) => w.startsWith(words.first))) return 1;
    if (title.contains(words.first)) return 2;
    return 3;
  }

  void _filter({bool rebuild = true}) {
    final words = _query.text.toLowerCase().trim().split(RegExp(r"\s+")).where((w) => w.isNotEmpty).toList();
    final chatItems = chats.chats.where((c) => c.dateDeleted == null).map(_chatItem).toList();
    if (words.isEmpty) {
      // Empty box: actions first, then recent conversations in list order.
      _results = [..._actions, ...chatItems.take(_maxResults)];
    } else {
      final scored = <MapEntry<_PaletteItem, int>>[];
      // Chats outrank actions at the same score: jumping to people is the common case.
      for (final item in chatItems) {
        final s = _score(item, words);
        if (s != null) scored.add(MapEntry(item, s * 2));
      }
      for (final item in _actions) {
        final s = _score(item, words);
        if (s != null) scored.add(MapEntry(item, s * 2 + 1));
      }
      // Stable sort keeps chat-list (most recent first) order within a score.
      mergeSort(scored, compare: (a, b) => a.value.compareTo(b.value));
      _results = scored.take(_maxResults).map((e) => e.key).toList();
    }
    _selected = 0;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    if (rebuild) setState(() {});
  }

  void _move(int delta) {
    if (_results.isEmpty) return;
    setState(() => _selected = (_selected + delta).clamp(0, _results.length - 1));
    const rowHeight = 52.0;
    const listPadding = 6.0;
    if (!_scroll.hasClients) return;
    final top = listPadding + _selected * rowHeight;
    final viewport = _scroll.position.viewportDimension;
    final max = _scroll.position.maxScrollExtent;
    if (top < _scroll.offset) {
      // The first row scrolls all the way up, padding included.
      _scroll.jumpTo(_selected == 0 ? 0 : top.clamp(0.0, max));
    } else if (top + rowHeight > _scroll.offset + viewport) {
      final bottom = top + rowHeight + (_selected == _results.length - 1 ? listPadding : 0);
      _scroll.jumpTo((bottom - viewport).clamp(0.0, max));
    }
  }

  void _run(int index) {
    if (index < 0 || index >= _results.length) return;
    final item = _results[index];
    Navigator.of(context).pop();
    // Let the palette close before navigating, so focus lands in the new view.
    WidgetsBinding.instance.addPostFrameCallback((_) => item.run());
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowDown) {
      _move(1);
    } else if (key == LogicalKeyboardKey.arrowUp) {
      _move(-1);
    } else if (key == LogicalKeyboardKey.pageDown) {
      _move(8);
    } else if (key == LogicalKeyboardKey.pageUp) {
      _move(-8);
    } else if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter) {
      _run(_selected);
    } else if (key == LogicalKeyboardKey.escape ||
        (key == LogicalKeyboardKey.keyK && HardwareKeyboard.instance.isControlPressed)) {
      // Ctrl+K toggles the palette closed, like Esc.
      Navigator.of(context).pop();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  void initState() {
    super.initState();
    _query.addListener(_filter);
    _filter(rebuild: false);
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  @override
  void dispose() {
    _query.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colorScheme;
    final width = (MediaQuery.of(context).size.width * 0.9).clamp(0.0, 560.0);
    final maxListHeight = (MediaQuery.of(context).size.height * 0.5).clamp(104.0, 416.0);

    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: EdgeInsets.only(top: MediaQuery.of(context).size.height * 0.14),
        child: Focus(
          onKeyEvent: _onKey,
          child: Material(
          color: colors.properSurface,
          elevation: 16,
          shadowColor: Colors.black54,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            width: width,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                    controller: _query,
                    focusNode: _focus,
                    style: theme.textTheme.titleMedium,
                    cursorColor: colors.primary,
                    decoration: InputDecoration(
                      hintText: "Search conversations and actions",
                      hintStyle: theme.textTheme.titleMedium!.copyWith(color: colors.outline),
                      prefixIcon: Icon(CupertinoIcons.search, color: colors.outline, size: 20),
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                ),
                Divider(height: 1, thickness: 0.5, color: colors.outline.withOpacity(0.3)),
                if (_results.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text("No matches", style: theme.textTheme.bodyMedium!.copyWith(color: colors.outline)),
                  )
                else
                  ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: maxListHeight),
                    child: ListView.builder(
                      controller: _scroll,
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      itemCount: _results.length,
                      itemExtent: 52,
                      itemBuilder: (context, i) => _row(context, _results[i], i == _selected, i),
                    ),
                  ),
              ],
            ),
          ),
        ),
        ),
      ),
    );
  }

  Widget _row(BuildContext context, _PaletteItem item, bool selected, int index) {
    final theme = context.theme;
    final colors = theme.colorScheme;
    final fg = selected ? colors.onPrimary : colors.onSurface;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Material(
        color: selected ? colors.primary : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => _run(index),
          child: MouseRegion(
            // onHover fires only when the mouse actually moves (unlike onEnter,
            // which fires as rows scroll under a parked cursor), so the arrow
            // keys keep the selection.
            onHover: (_) {
              if (_selected != index) setState(() => _selected = index);
            },
            child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                SizedBox(
                  width: 32,
                  child: item.chat != null
                      ? ContactAvatarGroupWidget(chat: item.chat, size: 30, editable: false)
                      : Icon(item.icon, size: 20, color: selected ? fg : colors.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge!.copyWith(color: fg),
                  ),
                ),
                if (item.subtitle != null) ...[
                  const SizedBox(width: 12),
                  Flexible(
                    child: Text(
                      item.subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: theme.textTheme.bodySmall!.copyWith(color: selected ? fg.withOpacity(0.85) : colors.outline),
                    ),
                  ),
                ],
              ],
            ),
          ),
          ),
        ),
      ),
    );
  }
}
