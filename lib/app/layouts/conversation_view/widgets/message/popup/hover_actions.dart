import 'dart:async';

import 'package:bluebubbles/helpers/helpers.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// Blue: a small toolbar that appears beside a message bubble on hover
/// (desktop), with React (or More), Reply, Copy and the time it was sent. It floats in the overlay so
/// it never shifts the conversation's layout, and stays up while the mouse
/// moves from the bubble onto it. It hides while the conversation scrolls.
class MessageHoverActions extends StatefulWidget {
  const MessageHoverActions({
    super.key,
    required this.child,
    required this.isFromMe,
    required this.canReact,
    required this.onOpenMenu,
    this.onReply,
    this.onCopy,
    this.sentAt,
  });

  final Widget child;
  final bool isFromMe;

  /// Whether tapbacks are possible; if not, the first button reads "More".
  final bool canReact;

  /// Opens the message's popup (tapbacks and every other option).
  final VoidCallback onOpenMenu;
  final VoidCallback? onReply;
  final VoidCallback? onCopy;

  /// When the message was sent, shown beside the buttons so the exact time is
  /// a hover away (on iOS it takes a swipe).
  final DateTime? sentAt;

  @override
  State<MessageHoverActions> createState() => MessageHoverActionsState();
}

class MessageHoverActionsState extends State<MessageHoverActions> {
  final OverlayPortalController _portal = OverlayPortalController();
  final LayerLink _link = LayerLink();
  Timer? _hideTimer;
  bool _overBubble = false;
  bool _overBar = false;
  ValueListenable<bool>? _scrolling;

  /// Hides the toolbar now, e.g. when the popup opens from a right-click.
  void hide() {
    _hideTimer?.cancel();
    _overBubble = false;
    _overBar = false;
    if (_portal.isShowing) _portal.hide();
  }

  void _update() {
    _hideTimer?.cancel();
    if ((_overBubble || _overBar) && !(_scrolling?.value ?? false)) {
      if (!_portal.isShowing) _portal.show();
    } else if (_scrolling?.value ?? false) {
      if (_portal.isShowing) _portal.hide();
    } else {
      // A short grace period lets the pointer cross the gap onto the toolbar.
      _hideTimer = Timer(const Duration(milliseconds: 150), () {
        if (mounted && !_overBubble && !_overBar && _portal.isShowing) _portal.hide();
      });
    }
  }

  void _run(VoidCallback action) {
    hide();
    action();
  }

  void _onScrollingChanged() {
    // Scrolling would carry the toolbar over the header or composer; hide it and
    // let the next hover bring it back.
    if (_scrolling?.value ?? false) {
      hide();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scrolling = Scrollable.maybeOf(context)?.position.isScrollingNotifier;
    if (scrolling != _scrolling) {
      _scrolling?.removeListener(_onScrollingChanged);
      _scrolling = scrolling;
      _scrolling?.addListener(_onScrollingChanged);
    }
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _scrolling?.removeListener(_onScrollingChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Sent bubbles sit on the right, so their toolbar goes on the left, and the
    // reverse. Pinned to the bubble's top edge, where it's in view on long bubbles.
    final fromMe = widget.isFromMe;
    return CompositedTransformTarget(
      link: _link,
      child: OverlayPortal(
        controller: _portal,
        overlayChildBuilder: (_) => Positioned(
          left: 0,
          top: 0,
          child: CompositedTransformFollower(
            link: _link,
            showWhenUnlinked: false,
            targetAnchor: fromMe ? Alignment.topLeft : Alignment.topRight,
            followerAnchor: fromMe ? Alignment.topRight : Alignment.topLeft,
            offset: Offset(fromMe ? -6 : 6, 0),
            child: MouseRegion(
              onEnter: (_) {
                _overBar = true;
                _update();
              },
              onExit: (_) {
                _overBar = false;
                _update();
              },
              child: _toolbar(context),
            ),
          ),
        ),
        child: MouseRegion(
          onEnter: (_) {
            _overBubble = true;
            _update();
          },
          onExit: (_) {
            _overBubble = false;
            _update();
          },
          child: widget.child,
        ),
      ),
    );
  }

  Widget _toolbar(BuildContext context) {
    final colors = context.theme.colorScheme;
    final buttons = <Widget>[
      widget.canReact
          ? _button(context, CupertinoIcons.smiley, "React", () => _run(widget.onOpenMenu))
          : _button(context, CupertinoIcons.ellipsis, "More", () => _run(widget.onOpenMenu)),
      if (widget.onReply != null) _button(context, CupertinoIcons.reply, "Reply", () => _run(widget.onReply!)),
      if (widget.onCopy != null) _button(context, CupertinoIcons.doc_on_doc, "Copy", () => _run(widget.onCopy!)),
    ];
    final sentAt = widget.sentAt;
    final time = sentAt == null ? "" : buildTime(sentAt.toLocal());
    if (time.isNotEmpty) {
      final label = Tooltip(
        message: buildFullDate(sentAt!.toLocal()),
        waitDuration: const Duration(milliseconds: 500),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text(time, style: context.theme.textTheme.labelSmall!.copyWith(color: colors.outline)),
        ),
      );
      // Keep the buttons next to the bubble and the time on the far side.
      if (widget.isFromMe) {
        buttons.insert(0, label);
      } else {
        buttons.add(label);
      }
    }
    return Material(
      color: colors.properSurface,
      elevation: 3,
      shadowColor: Colors.black38,
      shape: StadiumBorder(side: BorderSide(color: colors.outline.withOpacity(0.15), width: 0.5)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
        child: Row(mainAxisSize: MainAxisSize.min, children: buttons),
      ),
    );
  }

  Widget _button(BuildContext context, IconData icon, String tooltip, VoidCallback onTap) {
    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 500),
      child: InkResponse(
        onTap: onTap,
        radius: 16,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(icon, size: 16, color: context.theme.colorScheme.outline),
        ),
      ),
    );
  }
}
