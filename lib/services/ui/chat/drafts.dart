import 'package:bluebubbles/database/models.dart';
import 'package:get/get.dart';

/// Blue: drafts the chat list can react to.
///
/// Drafts are stored on the chat ([Chat.textFieldText] and
/// [Chat.textFieldAttachments]) when the composer closes. This map mirrors the
/// latest draft per chat GUID so chat list tiles rebuild when it changes, even
/// when the tile holds a different [Chat] instance than the composer.
final RxMap<String, ({String text, int attachments})> liveDrafts = <String, ({String text, int attachments})>{}.obs;

/// Records a chat's draft so its chat list tile updates.
///
/// Deferred to a microtask: this is called from the composer's dispose, while
/// the widget tree is locked, and changing an Rx value there would rebuild
/// tiles mid-teardown.
void noteDraft(Chat chat, {required String text, required int attachments}) {
  final guid = chat.guid;
  Future.microtask(() => liveDrafts[guid] = (text: text, attachments: attachments));
}

/// The draft to show for [chat] in the chat list, or null if there is none.
/// Reads [liveDrafts] so an Obx around the caller rebuilds on change.
String? draftPreview(Chat chat) {
  final live = liveDrafts[chat.guid];
  final text = (live?.text ?? chat.textFieldText ?? "").trim();
  if (text.isNotEmpty) return text.replaceAll(RegExp(r"\s*\n\s*"), " ");
  final attachments = live?.attachments ?? chat.textFieldAttachments.length;
  if (attachments == 0) return null;
  return attachments == 1 ? "1 attachment" : "$attachments attachments";
}
