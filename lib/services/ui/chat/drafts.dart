import 'package:bluebubbles/database/models.dart';
import 'package:get/get.dart';

/// Blue: drafts the chat list can react to.
///
/// Drafts themselves are stored on the chat ([Chat.textFieldText] and
/// [Chat.textFieldAttachments]) when the composer closes. This map only tells
/// chat list tiles that a draft changed, keyed by chat GUID, so they rebuild.
final RxMap<String, String> liveDrafts = <String, String>{}.obs;

/// Records a chat's draft text so its chat list tile updates.
void noteDraft(Chat chat, String text) => liveDrafts[chat.guid] = text;

/// The draft to show for [chat] in the chat list, or null if there is none.
/// Reads [liveDrafts] so an Obx around the caller rebuilds on change.
String? draftPreview(Chat chat) {
  final text = (liveDrafts.containsKey(chat.guid) ? liveDrafts[chat.guid] : chat.textFieldText)?.trim() ?? "";
  if (text.isNotEmpty) return text.replaceAll(RegExp(r"\s*\n\s*"), " ");
  final attachments = chat.textFieldAttachments.length;
  if (attachments == 0) return null;
  return attachments == 1 ? "1 attachment" : "$attachments attachments";
}
