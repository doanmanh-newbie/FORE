import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../app/app_routes.dart';
import '../../inventory/presentation/ingredient_screens.dart';
import '../../inventory/presentation/waste_screens.dart';
import '../../inventory/presentation/week_review_screen.dart';
import '../../owner/application/owner_tab_requests.dart';
import '../../settings/presentation/audit_screen.dart';
import '../domain/assistant_models.dart';

/// Mở màn nguồn của một câu trả lời. Tab trang chủ: gửi yêu cầu cho trang chủ
/// (trang chủ tự quay về trang đầu rồi đổi tab); màn con: push lên trên màn Hỏi Fore.
void openAssistantDestination(
  BuildContext context,
  AssistantSourceCode code, {
  String? target,
}) {
  void tab(int index, {String? shiftTarget}) =>
      context.read<OwnerTabRequests>().request(index, target: shiftTarget);
  void push(Widget screen) => Navigator.of(context)
      .push<void>(MaterialPageRoute<void>(builder: (_) => screen));

  switch (code) {
    case AssistantSourceCode.tongQuan:
      tab(0);
    case AssistantSourceCode.doiSoat:
      tab(1, shiftTarget: target);
    case AssistantSourceCode.thucDon:
      tab(2);
    case AssistantSourceCode.kho:
      tab(3);
    case AssistantSourceCode.khoHaoHut:
      push(const WasteOverviewScreen());
    case AssistantSourceCode.khoNguyenLieu:
      push(IngredientListScreen(initialSearch: target));
    case AssistantSourceCode.khoTuan:
      push(const WeekReviewScreen());
    case AssistantSourceCode.nhanVien:
      Navigator.of(context).pushNamed(AppRoutes.team);
    case AssistantSourceCode.nhatKy:
      push(const AuditScreen());
  }
}
