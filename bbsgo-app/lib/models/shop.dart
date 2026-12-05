import 'json.dart';

class ShopProduct {
  const ShopProduct({
    required this.id,
    required this.title,
    required this.desc,
    required this.price,
    required this.stock,
    required this.icon,
    required this.image,
    required this.shopNo,
    required this.kind,
    required this.needGameId,
    required this.monthlyLimit,
    required this.monthlyLeft,
    required this.unit,
    required this.note,
  });

  final String id;
  final String title;
  final String desc;
  final int price;

  /// -1 表示不限量，0 表示已兑完
  final int stock;
  final String icon;
  final String image;
  final int shopNo;
  final String kind;
  final bool needGameId;
  final int monthlyLimit;

  /// 本月剩余可兑换次数；-1 表示未知 / 不限。
  final int monthlyLeft;
  final String unit;
  final String note;

  bool get isMakeupCard => kind == 'makeupCard';

  bool get hasMonthlyLimit => monthlyLimit > 0;

  bool get soldOut => stock == 0;

  String get stockText {
    if (stock < 0) return '不限量';
    if (stock == 0) return '已兑完';
    return '剩 $stock 件';
  }

  factory ShopProduct.fromJson(Map<String, dynamic> json) {
    return ShopProduct(
      id: jString(json['id']),
      title: jString(json['title']),
      desc: jString(json['desc']),
      price: jInt(json['price']),
      stock: jInt(json['stock'], -1),
      icon: jString(json['icon']),
      image: jString(json['image']),
      shopNo: jInt(json['shopNo'], 1),
      kind: jString(json['kind']),
      needGameId: jBool(json['needGameId']),
      monthlyLimit: jInt(json['monthlyLimit']),
      monthlyLeft: jInt(json['monthlyLeft'], -1),
      unit: jString(json['unit']),
      note: jString(json['note']),
    );
  }
}

class ShopAccess {
  const ShopAccess({
    required this.no,
    required this.name,
    required this.emoji,
    required this.hint,
    required this.threshold,
    required this.levelNeed,
    required this.mystery,
    required this.unlocked,
  });

  final int no;
  final String name;
  final String emoji;
  final String hint;
  final int? threshold;
  final int levelNeed;
  final bool mystery;
  final bool unlocked;

  factory ShopAccess.fromJson(Map<String, dynamic> json) {
    return ShopAccess(
      no: jInt(json['no'], 1),
      name: jString(json['name']),
      emoji: jString(json['emoji']),
      hint: jString(json['hint']),
      threshold: jIntOrNull(json['threshold']),
      levelNeed: jInt(json['levelNeed']),
      mystery: jBool(json['mystery']),
      unlocked: jBool(json['unlocked']),
    );
  }
}

class ShopOrder {
  const ShopOrder({
    required this.id,
    required this.title,
    required this.price,
    required this.status,
    required this.deliverStatus,
    required this.gameId,
    required this.createTime,
    required this.shopNo,
  });

  final String id;
  final String title;
  final int price;
  final String status;
  final String deliverStatus;
  final String gameId;
  final int createTime;
  final int shopNo;

  String get statusText {
    switch (status) {
      case 'pending':
        return '待发放';
      case 'done':
        return '已发放';
      case 'cancel':
        return '已取消';
      default:
        return status;
    }
  }

  factory ShopOrder.fromJson(Map<String, dynamic> json) {
    return ShopOrder(
      id: jString(json['id']),
      title: jString(json['title']),
      price: jInt(json['price']),
      status: jString(json['status']),
      deliverStatus: jString(json['deliverStatus']),
      gameId: jString(json['gameId']),
      createTime: jInt(json['createTime']),
      shopNo: jInt(json['shopNo']),
    );
  }
}

class ShopLedgerItem {
  const ShopLedgerItem({
    required this.id,
    required this.delta,
    required this.balance,
    required this.reason,
    required this.time,
  });

  final String id;
  final int delta;
  final int balance;
  final String reason;
  final int time;

  factory ShopLedgerItem.fromJson(Map<String, dynamic> json) {
    return ShopLedgerItem(
      id: jString(json['id']),
      delta: jInt(json['delta']),
      balance: jInt(json['balance']),
      reason: jString(json['reason']),
      time: jInt(json['time']),
    );
  }
}

class ShopSelf {
  const ShopSelf({
    required this.points,
    required this.gameId,
    required this.monthEarned,
    required this.rateLabel,
    required this.makeupCards,
    required this.makeupUsed,
    required this.makeupLimit,
    required this.exp,
    required this.level,
    required this.maxLevel,
    required this.levelNextAt,
    required this.levelProgress,
    required this.orders,
    required this.ledger,
  });

  final int points;
  final String gameId;
  final int monthEarned;
  final String rateLabel;
  final int makeupCards;
  final int makeupUsed;
  final int makeupLimit;
  final int exp;
  final int level;
  final int maxLevel;
  final int levelNextAt;
  final double levelProgress;
  final List<ShopOrder> orders;
  final List<ShopLedgerItem> ledger;

  bool get isMaxLevel => level >= maxLevel;

  factory ShopSelf.fromJson(Map<String, dynamic> json) {
    return ShopSelf(
      points: jInt(json['points']),
      gameId: jString(json['gameId']),
      monthEarned: jInt(json['monthEarned']),
      rateLabel: jString(json['rateLabel']),
      makeupCards: jInt(json['makeupCards']),
      makeupUsed: jInt(json['makeupUsed']),
      makeupLimit: jInt(json['makeupLimit']),
      exp: jInt(json['exp']),
      level: jInt(json['level']),
      maxLevel: jInt(json['maxLevel'], 20),
      levelNextAt: jInt(json['levelNextAt']),
      levelProgress: jDouble(json['levelProgress']),
      orders: jList(json['orders'])
          .whereType<Map<String, dynamic>>()
          .map(ShopOrder.fromJson)
          .toList(),
      ledger: jList(json['ledger'])
          .whereType<Map<String, dynamic>>()
          .map(ShopLedgerItem.fromJson)
          .toList(),
    );
  }
}

class ShopBootstrap {
  const ShopBootstrap({
    required this.products,
    required this.me,
    required this.shops,
    required this.isAdmin,
  });

  final List<ShopProduct> products;
  final ShopSelf? me;
  final List<ShopAccess> shops;
  final bool isAdmin;

  factory ShopBootstrap.fromJson(Map<String, dynamic> json) {
    final rawMe = json['me'];
    return ShopBootstrap(
      products: jList(json['products'])
          .whereType<Map<String, dynamic>>()
          .map(ShopProduct.fromJson)
          .toList(),
      me: rawMe is Map<String, dynamic> ? ShopSelf.fromJson(rawMe) : null,
      shops: jList(json['shops'])
          .whereType<Map<String, dynamic>>()
          .map(ShopAccess.fromJson)
          .toList(),
      isAdmin: jBool(json['isAdmin']),
    );
  }
}

class RedeemResult {
  const RedeemResult({required this.points, this.makeupCards});

  final int points;
  final int? makeupCards;

  factory RedeemResult.fromJson(Map<String, dynamic> json) {
    return RedeemResult(
      points: jInt(json['points']),
      makeupCards: jIntOrNull(json['makeupCards']),
    );
  }
}
