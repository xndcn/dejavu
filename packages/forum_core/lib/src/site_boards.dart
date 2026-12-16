import 'board_catalog.dart';
import 'models.dart';
import 'trade_signal.dart';

/// Offline seeds and extension bindings shipped with each supported forum.
BoardCatalog siteBoardCatalog(String siteId) => siteId == '4d4y'
    ? BoardCatalog(
        siteId,
        const [
          Board(id: '2', name: 'Discovery', subtitle: '发现与讨论'),
          Board(id: '6', name: 'Buy & Sell', subtitle: '二手与交易'),
          Board(id: '63', name: '已完成交易', parentId: '6', isSubforum: true),
          Board(id: '64', name: '只讨论 2.0', parentId: '2', isSubforum: true),
          Board(id: '70', name: '俄乌战争', parentId: '2', isSubforum: true),
        ],
        displayName: '4D4Y',
        defaultVisibleRootIds: const ['2'],
        bindings: const {
          TradeExtension.id: {'6'},
        },
        defaultLenses: const {'6': 'trade'},
        intelligenceBoardIds: const ['2', '6'],
      )
    : BoardCatalog(siteId, const []);
