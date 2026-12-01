import 'package:flutter/material.dart';

import '../core/design/app_theme.dart';
import '../core/design/colors.dart';
import '../core/design/spacing.dart';
import '../core/design/typography.dart';
import '../core/widgets/brand_logo.dart';

/// Bảng màu Super-Admin đồng bộ trực tiếp theo bộ "Navy" mới của Fore (`DESIGN.md`):
/// Xanh Navy chính (#1E4A72), Xanh phụ (#2F6699), điểm nhấn sáng (#4A88C4),
/// Xanh nhạt (#DCE7F3 / #C7DAF0) trên nền xám lạnh (#F4F6F9) và thẻ trắng (#FFFFFF).
/// Giữ nguyên tên hằng số cũ để các màn hình Admin không phải đổi chỗ gọi.
abstract final class AdminPalette {
  static const forestDark = Color(0xFF1E4A72);
  static const forestTeal = Color(0xFF2F6699);
  static const logoTeal = Color(0xFF4A88C4);
  static const logoInk = Color(0xFF14233A);
  static const mintSoft = Color(0xFFDCE7F3);
  static const mintMuted = Color(0xFFC7DAF0);
  static const cream = Color(0xFFF4F6F9);
  static const white = Color(0xFFFFFFFF);
}

/// Theme của Fore Admin Web: kế thừa toàn bộ nền tảng `AppTheme` trong `lib/core/`
/// và đồng bộ hoàn toàn sang bộ màu Navy của ứng dụng chính.
abstract final class AdminTheme {
  static ThemeData light() => _apply(AppTheme.light(), isDark: false);

  static ThemeData dark() => _apply(AppTheme.dark(), isDark: true);

  static ThemeData _apply(ThemeData base, {required bool isDark}) {
    final primaryButtonBg =
        isDark ? AdminPalette.logoTeal : AdminPalette.forestDark;
    final primaryButtonFg =
        isDark ? AdminPalette.logoInk : AdminPalette.white;
    final pill = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadius.pill),
    );

    return base.copyWith(
      colorScheme: base.colorScheme.copyWith(
        primary: isDark ? AdminPalette.logoTeal : AdminPalette.forestDark,
        secondary: AdminPalette.forestTeal,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(AppSizes.controlHeight),
          shape: pill,
          backgroundColor: primaryButtonBg,
          foregroundColor: primaryButtonFg,
          disabledBackgroundColor:
              isDark ? AppPalette.dark.disabledFill : AppPalette.light.disabledFill,
          disabledForegroundColor:
              isDark ? AppPalette.dark.textSecondary : AppPalette.light.textSecondary,
          elevation: 0,
          textStyle: const TextStyle(
            fontFamily: AppFonts.body,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(AppSizes.controlHeight),
          shape: pill,
          foregroundColor:
              isDark ? AdminPalette.mintSoft : AdminPalette.forestDark,
          side: BorderSide(
            color: isDark ? AdminPalette.logoTeal : AdminPalette.forestDark,
          ),
          textStyle: const TextStyle(
            fontFamily: AppFonts.body,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, AppSizes.controlHeight),
          foregroundColor:
              isDark ? AdminPalette.mintSoft : AdminPalette.forestDark,
        ),
      ),
      navigationRailTheme: const NavigationRailThemeData(
        backgroundColor: AdminPalette.forestDark,
        indicatorColor: AdminPalette.forestTeal,
        indicatorShape: StadiumBorder(),
        selectedIconTheme: IconThemeData(color: AdminPalette.white),
        unselectedIconTheme: IconThemeData(color: AdminPalette.mintMuted),
        selectedLabelTextStyle: TextStyle(
          fontFamily: AppFonts.body,
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: AdminPalette.white,
        ),
        unselectedLabelTextStyle: TextStyle(
          fontFamily: AppFonts.body,
          fontSize: 13,
          fontWeight: FontWeight.w500,
          color: AdminPalette.mintMuted,
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        selectedColor: primaryButtonBg,
        labelStyle: TextStyle(
          fontFamily: AppFonts.body,
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: isDark ? AdminPalette.mintSoft : AdminPalette.forestDark,
        ),
        secondaryLabelStyle: TextStyle(
          fontFamily: AppFonts.body,
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: primaryButtonFg,
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? AdminPalette.white
              : AppColors.textSecondary,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? AdminPalette.forestDark
              : AppColors.disabledFill,
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? AdminPalette.forestDark
              : AppColors.border,
        ),
      ),
    );
  }
}

/// Dùng trực tiếp logo chữ F tông Navy mới của Fore (`assets/brand/fore_f.png`)
/// thông qua [BrandMark] trong `lib/core/widgets/brand_logo.dart`.
class AdminBrandMark extends StatelessWidget {
  const AdminBrandMark({super.key, this.size = 44});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Logo Fore',
      child: BrandMark(size: size),
    );
  }
}

/// Huy hiệu tròn nền trắng chứa [AdminBrandMark], nổi bật trên header và thanh điều hướng Navy.
class AdminLogoBadge extends StatelessWidget {
  const AdminLogoBadge({super.key, this.size = 44});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: AdminPalette.white,
        shape: BoxShape.circle,
      ),
      child: AdminBrandMark(size: size * 0.64),
    );
  }
}
