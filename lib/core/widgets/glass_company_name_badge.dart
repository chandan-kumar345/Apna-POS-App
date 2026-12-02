import 'dart:ui';
import 'package:flutter/material.dart';
import '../services/sound_service.dart';
import 'connection_status_badge.dart';

class GlassCompanyNameBadge extends StatelessWidget {
  final String name;
  final VoidCallback? onTap;
  final bool hasDropdown;
  final bool isDropdownOpen;
  final bool isNeumorphic;
  final bool showConnectionStatus;

  const GlassCompanyNameBadge({
    super.key,
    required this.name,
    this.onTap,
    this.hasDropdown = false,
    this.isDropdownOpen = false,
    this.isNeumorphic = false,
    this.showConnectionStatus = true,
  });

  Widget _buildBadgeContent({
    required String displayName,
    required Color foregroundColor,
    List<Shadow>? textShadows,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showConnectionStatus) ...[
          const ConnectionStatusDot(size: 9.5),
          const SizedBox(width: 7),
        ],
        Flexible(
          child: Text(
            displayName,
            style: TextStyle(
              fontSize: isNeumorphic ? 14.0 : 15.0,
              fontWeight: FontWeight.w800,
              color: foregroundColor,
              letterSpacing: -0.25,
              shadows: textShadows,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (hasDropdown) ...[
          const SizedBox(width: 3),
          AnimatedRotation(
            turns: isDropdownOpen ? 0.5 : 0.0,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeInOutCubic,
            child: Icon(
              Icons.keyboard_arrow_down_rounded,
              color: foregroundColor,
              size: 17.5,
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final displayName = name.trim().isNotEmpty ? name : 'My Business';
    final badgePadding = isNeumorphic
        ? EdgeInsets.fromLTRB(
            showConnectionStatus ? 10.0 : (hasDropdown ? 11.0 : 13.0),
            8.5,
            hasDropdown ? 10.0 : 13.0,
            8.5,
          )
        : EdgeInsets.fromLTRB(
            showConnectionStatus ? 11.0 : (hasDropdown ? 12.0 : 14.0),
            7.0,
            hasDropdown ? 12.0 : 14.0,
            7.0,
          );

    return RepaintBoundary(
      child: InkWell(
        onTap: onTap == null
            ? null
            : () {
                SoundService.playButtonClick();
                onTap!();
              },
        borderRadius: BorderRadius.circular(999),
        child: isNeumorphic
            ? AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: badgePadding,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  gradient: const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0xFFFFFFFF),
                      Color(0xFFF2F7FD),
                    ],
                  ),
                  border: Border.all(
                    color: isDropdownOpen
                        ? const Color(0xFF93C5FD)
                        : const Color(0xFFD5E1F0),
                    width: 1.15,
                  ),
                  boxShadow: [
                    const BoxShadow(
                      color: Colors.white,
                      offset: Offset(-2.0, -2.0),
                      blurRadius: 4,
                      spreadRadius: 0.5,
                    ),
                    BoxShadow(
                      color: const Color(0xFFA8BBD3).withValues(alpha: 0.45),
                      offset: const Offset(2.0, 3.0),
                      blurRadius: 6,
                    ),
                  ],
                ),
                child: _buildBadgeContent(
                  displayName: displayName,
                  foregroundColor: const Color(0xFF071A38),
                ),
              )
            : ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    padding: badgePadding,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: isDropdownOpen
                            ? [
                                Colors.white.withValues(alpha: 0.32),
                                Colors.white.withValues(alpha: 0.16),
                              ]
                            : [
                                Colors.white.withValues(alpha: 0.22),
                                Colors.white.withValues(alpha: 0.08),
                              ],
                      ),
                      border: Border.all(
                        color: isDropdownOpen
                            ? const Color(0xFF60A5FA).withValues(alpha: 0.6)
                            : Colors.white.withValues(alpha: 0.3),
                        width: 1.1,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF00C2FF).withValues(alpha: isDropdownOpen ? 0.28 : 0.18),
                          blurRadius: isDropdownOpen ? 16 : 12,
                          spreadRadius: isDropdownOpen ? 2 : 1,
                        ),
                      ],
                    ),
                    child: _buildBadgeContent(
                      displayName: displayName,
                      foregroundColor: Colors.white,
                      textShadows: const [
                        Shadow(
                          color: Colors.black45,
                          blurRadius: 4,
                          offset: Offset(0, 1),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}
