import 'package:bluebubbles/app/layouts/conversation_view/pages/conversation_view.dart';
import 'package:bluebubbles/app/wrappers/stateful_boilerplate.dart';
import 'package:bluebubbles/blue.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_acrylic/window_effect.dart';
import 'package:get/get.dart';

class InitialWidgetRight extends StatefulWidget {
  const InitialWidgetRight({super.key});

  @override
  State<StatefulWidget> createState() => _InitialWidgetRightState();
}

class _InitialWidgetRightState extends OptimizedState<InitialWidgetRight> {
  /// Blue opens the most recent conversation once per launch, like Mac
  /// Messages. After that, an empty pane means the user closed the chat.
  static bool _autoOpened = false;
  Worker? _waitForChats;

  @override
  void initState() {
    super.initState();
    if (!kBlueSimple || !kIsDesktop || _autoOpened) return;
    if (chats.loadedChatBatch.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openMostRecent());
    } else {
      _waitForChats = once(chats.loadedChatBatch, (loaded) {
        if (loaded == true) _openMostRecent();
      });
    }
  }

  void _openMostRecent() {
    if (!mounted || _autoOpened || !ss.settings.finishedSetup.value) return;
    _autoOpened = true;
    // A notification or deep link may already have opened a chat.
    if (cm.activeChat != null || !ns.isTabletMode(context)) return;
    Chat? recent;
    for (final chat in chats.chats) {
      if (chat.isArchived == true || chat.dateDeleted != null) continue;
      final date = chat.dbOnlyLatestMessageDate;
      if (recent == null || (date != null && date.isAfter(recent.dbOnlyLatestMessageDate ?? DateTime(0)))) {
        recent = chat;
      }
    }
    if (recent == null) return;
    ns.pushAndRemoveUntil(context, ConversationView(chat: recent), (route) => route.isFirst);
  }

  @override
  void dispose() {
    _waitForChats?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Obx(
      () => Scaffold(
        backgroundColor: ss.settings.windowEffect.value != WindowEffect.disabled ? Colors.transparent : context.theme.colorScheme.background,
        extendBodyBehindAppBar: true,
        body: Center(
          child: Text(
            chats.chats.isEmpty ? "No conversations yet" : "Select a conversation",
            style: context.theme.textTheme.bodyLarge!.copyWith(color: context.theme.colorScheme.outline),
          ),
        ),
      ),
    );
  }
}
