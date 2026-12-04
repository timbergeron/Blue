import 'dart:async';

import 'package:bluebubbles/helpers/helpers.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// Blue: a small toolbar that appears beside a message bubble on hover
/// (desktop), with React, Reply and Copy. It floats in the overlay so it never
/// shifts the conversation's layout, and stays up while the mouse moves from
/// the bubble onto it.
class MessageHoverActions extends StatefulWidget {
  const MessageHoverActions({
    super.key,
    required this.child,
    required this.isFromMe,
    required this.onReact,
    this.onReply,
    this.onCopy,
  });

  final Widget child;
  final bool isFromMe;
  final VoidCallback onReact;
  final VoidCallback? onReply;
  final VoidCallback? onCopy;

  @override
  State<MessageHoverActions> createState() => _MessageHoverActionsState();
}

class _MessageHoverActionsState extends State<MessageHoverActions> {
  final OverlayPortalController _portal = OverlayPortalController();
  final LayerLink _link = LayerLink();
  Timer? _hideTimer;
  bool _overBubble = false;
  bool _overBar = false;

  void _update() {
    _hideTimer?.cancel();
    if (_overBubble || _overBar) {
      if (!_portal.isShowing) _portal.show();
    } else {
      // A short grace period lets the pointer cross the gap onto the toolbar.
      _hideTimer = Timer(const Duration(milliseconds: 150), () {
        if (mounted && !_overBubble && !_overBar && _portal.isShowing) _portal.hide();
      });
    }
  }

  void _run(VoidCallback action) {
    _hideTimer?.cancel();
    _overBubble = false;
    _overBar = false;
    if (_portal.isShowing) _portal.hide();
    action();
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Sent bubbles sit on the right, so their toolbar goes on the left, and the reverse.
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
            targetAnchor: fromMe ? Alignment.centerLeft : Alignment.centerRight,
            followerAnchor: fromMe ? Alignment.centerRight : Alignment.centerLeft,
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
      _button(context, CupertinoIcons.smiley, "React", () => _run(widget.onReact)),
      if (widget.onReply != null) _button(context, CupertinoIcons.reply, "Reply", () => _run(widget.onReply!)),
      if (widget.onCopy != null) _button(context, CupertinoIcons.doc_on_doc, "Copy", () => _run(widget.onCopy!)),
    ];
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
