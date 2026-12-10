import 'package:flutter/material.dart';
import '../models/room.dart';
import '../models/tenant.dart';

class RoomCard extends StatelessWidget {
  final RoomModel room;
  final List<Tenant> activeRoomTenants;
  final List<Tenant> vacatedRoomTenants;
  final int Function(Tenant t) getRent;
  final int Function(Tenant t) getPaid;
  final int Function(Tenant t) getPrevDue;
  final int Function(Tenant t) getCurBal;
  final bool Function(Tenant t) isCurDue;
  final bool Function(Tenant t) isOverdue;
  final VoidCallback onEditRoom;
  final void Function(int bedIdx, Tenant? tenant) onTapBed;
  final void Function(Tenant tenant) onTapVacated;

  const RoomCard({
    super.key,
    required this.room,
    required this.activeRoomTenants,
    required this.vacatedRoomTenants,
    required this.getRent,
    required this.getPaid,
    required this.getPrevDue,
    required this.getCurBal,
    required this.isCurDue,
    required this.isOverdue,
    required this.onEditRoom,
    required this.onTapBed,
    required this.onTapVacated,
  });

  String _shortDate(String iso) {
    final p = iso.split('-');
    return p.length == 3 ? '${p[2]}/${p[1]}' : iso;
  }

  @override
  Widget build(BuildContext context) {
    const green = Color(0xFF15803D);
    const red = Color(0xFFDC2626);
    const blue = Color(0xFF2563EB);
    const amber = Color(0xFFD97706);

    final occ = activeRoomTenants.length;
    final full = occ >= room.totalBeds;
    final vacant = occ == 0;
    final bg = full
        ? const Color(0xFFE6F6EC)
        : (vacant ? const Color(0xFFE8F0FE) : const Color(0xFFFEF3E2));
    final fg = full
        ? green
        : (vacant ? const Color(0xFF1D4ED8) : const Color(0xFFB45309));
    final label =
        full ? 'Fully occupied' : (vacant ? 'Vacant' : 'Partially occupied');
    final hasExtraLines = activeRoomTenants.any((t) =>
        getPrevDue(t) > 0 || (t.autoVacate && t.vacateDate.isNotEmpty));

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: onEditRoom,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(Icons.door_front_door_outlined, color: fg),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        room.name,
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 17),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$occ/${room.totalBeds} beds full • Rent: ₹${room.defaultRent}\nPer bed',
                        style: TextStyle(
                            color: Colors.grey.shade600,
                            fontSize: 13,
                            height: 1.2),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                      color: bg, borderRadius: BorderRadius.circular(20)),
                  child: Text(
                    label,
                    style: TextStyle(
                        color: fg, fontWeight: FontWeight.w600, fontSize: 12),
                  ),
                ),
                const SizedBox(width: 4),
                Icon(Icons.chevron_right, color: Colors.grey.shade600, size: 20),
              ],
            ),
          ),
          const SizedBox(height: 12),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: room.totalBeds,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: hasExtraLines ? 2.15 : 3.4,
            ),
            itemBuilder: (_, bed) {
              final m = activeRoomTenants.where((x) => x.bedIndex == bed);
              final t = m.isEmpty ? null : m.first;
              if (t == null) {
                return InkWell(
                  onTap: () => onTapBed(bed, null),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF0FDF4),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFBBF7D0)),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.bed_outlined, size: 16, color: green),
                        SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Vacant',
                            style: TextStyle(
                              color: green,
                              fontWeight: FontWeight.w500,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        Icon(Icons.add, size: 16, color: green),
                      ],
                    ),
                  ),
                );
              }
              final rent = getRent(t);
              final prevBal = getPrevDue(t);
              final curBal = getCurBal(t);
              final curDue = isCurDue(t);
              final dueNow = prevBal + (curDue ? curBal : 0);
              final totalBal = prevBal + curBal;
              final displayAmt =
                  totalBal == 0 ? rent : (dueNow > 0 ? dueNow : curBal);
              final color = totalBal == 0 ? green : (dueNow > 0 ? red : blue);
              final hasSched = t.autoVacate && t.vacateDate.isNotEmpty;
              return InkWell(
                onTap: () => onTapBed(bed, t),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Theme.of(context).brightness == Brightness.dark
                        ? Colors.grey.shade900
                        : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: prevBal > 0
                          ? red.withOpacity(0.5)
                          : (hasSched
                              ? amber.withOpacity(0.7)
                              : Colors.grey.shade300),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.person_outline,
                          size: 16, color: Colors.grey.shade700),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              t.name,
                              style: const TextStyle(
                                  fontSize: 12.5, fontWeight: FontWeight.w600),
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (prevBal > 0) ...[
                              Text(
                                'Prev: ₹$prevBal',
                                style: const TextStyle(
                                  fontSize: 10,
                                  color: red,
                                  fontWeight: FontWeight.w600,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                              if (curBal > 0)
                                Text(
                                  curDue
                                      ? 'Cur: ₹$curBal'
                                      : 'Due ${t.dueDay}: ₹$curBal',
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: curDue ? red : blue,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                            ],
                            if (hasSched)
                              Text(
                                'Leaves ${_shortDate(t.vacateDate)}',
                                style: const TextStyle(
                                  fontSize: 9.5,
                                  color: amber,
                                  fontWeight: FontWeight.bold,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                          ],
                        ),
                      ),
                      Text(
                        '₹$displayAmt',
                        style: TextStyle(
                            color: color,
                            fontWeight: FontWeight.bold,
                            fontSize: 12.5),
                      ),
                      Icon(Icons.chevron_right,
                          size: 14, color: Colors.grey.shade500),
                    ],
                  ),
                ),
              );
            },
          ),
          if (vacatedRoomTenants.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final vt in vacatedRoomTenants)
                  InkWell(
                    onTap: () => onTapVacated(vt),
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.grey.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.logout,
                              size: 13, color: Colors.grey.shade700),
                          const SizedBox(width: 4),
                          Text(
                            'Vacated: ${vt.name}${vt.vacateDate.isNotEmpty ? ' (${_shortDate(vt.vacateDate)})' : ''}',
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.grey.shade700,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
