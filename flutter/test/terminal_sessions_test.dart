import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/mobile/terminal_session_manager.dart';
import 'package:flutter_hbb/mobile/terminal_session_panel.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_test/flutter_test.dart';

class _Binding extends Fake implements RustdeskImpl {
  @override
  String translate(
          {required String name, required String locale, dynamic hint}) =>
      name;
}

void main() {
  setUpAll(() {
    platformFFI.setBindingForTesting(_Binding());
  });

  group('persistent session helpers', () {
    test('parses persistent ids from lists, json strings and event maps', () {
      expect(
        parsePersistentTerminalSessionIds([3, 1, '2', 1, -1, 'bad', null]),
        [1, 2, 3],
      );
      expect(
        parsePersistentTerminalSessionIds('["4", 2, 2, -3, "x"]'),
        [2, 4],
      );
      expect(parsePersistentTerminalSessionIds('not json'), isEmpty);
      expect(parsePersistentTerminalSessionIds(null), isEmpty);
      expect(
        parsePersistentTerminalSessionIds({
          kPersistentTerminalSessionsKey: [5, '6', -2],
        }),
        [5, 6],
      );
      expect(
        persistentSessionIdsFromEvent({
          'type': 'opened',
          kPersistentTerminalSessionsKey: [2, 0],
        }),
        [0, 2],
      );
    });

    test('filters out ids that are already managed', () {
      expect(
        persistentSessionIdsToRestore(
          persistentSessions: [0, 1, 2, '3'],
          existingTerminalIds: [0, 2],
        ),
        [1, 3],
      );
    });
  });

  group('TerminalSessionManager', () {
    test('creates, switches and closes sessions with unique terminal ids',
        () async {
      final closed = <String>[];
      final created = <int>[];
      final selected = <int>[];
      final manager = TerminalSessionManager(
        peerId: 'peer_1',
        initialTerminalIds: const [0],
        labelBuilder: (id) => 'Shell $id',
      );
      manager.onSessionCreated = (session) => created.add(session.terminalId);
      manager.onSessionSelected = (session) => selected.add(session.terminalId);
      manager.onSessionClose = (session, closeRemote) async {
        closed.add('${session.terminalId}:$closeRemote');
      };

      expect(manager.sessions.single.terminalId, 0);
      expect(manager.selectedTerminalId, 0);
      expect(manager.selectedSession?.label, 'Shell 0');

      final first = manager.createSession();
      expect(first.terminalId, 1);
      expect(first.label, 'Shell 1');
      expect(manager.selectedTerminalId, 1);

      expect(manager.selectSession(0), isTrue);
      expect(manager.selectedTerminalId, 0);
      expect(manager.selectNext(), isTrue);
      expect(manager.selectedTerminalId, 1);
      expect(manager.selectPrevious(), isTrue);
      expect(manager.selectedTerminalId, 0);
      expect(manager.selectSession(99), isFalse);

      final duplicate = manager.createSession(terminalId: 1, select: false);
      expect(identical(duplicate, manager.sessionById(1)), isTrue);
      expect(manager.length, 2);
      expect(manager.allocateTerminalId(preferred: 1), 2);
      expect(manager.allocateTerminalId(preferred: 5), 5);
      expect(
        () => manager.allocateTerminalId(preferred: -1),
        throwsArgumentError,
      );

      await manager.closeSession(0);
      expect(manager.sessions.map((session) => session.terminalId), [1]);
      expect(manager.selectedTerminalId, 1);
      expect(closed, ['0:true']);
      expect(created, [1]);
      expect(selected, [1, 0, 1, 0, 1]);
    });

    test('restores only missing persistent sessions and keeps selection', () {
      final manager = TerminalSessionManager(
        initialTerminalIds: [2],
        labelBuilder: (id) => 'Shell $id',
      );
      final created = <int>[];
      final selected = <int>[];
      manager.onSessionCreated = (session) => created.add(session.terminalId);
      manager.onSessionSelected = (session) => selected.add(session.terminalId);

      final added = manager.restoreSessions([3, 1, 2, 1]);
      expect(added.map((session) => session.terminalId), [1, 3]);
      expect(manager.sessions.map((session) => session.terminalId), [2, 1, 3]);
      expect(manager.selectedTerminalId, 2);
      expect(created, [1, 3]);
      expect(selected, isEmpty);

      final emptyManager = TerminalSessionManager();
      final firstSelection = <int>[];
      final firstCreated = <int>[];
      emptyManager.onSessionCreated =
          (session) => firstCreated.add(session.terminalId);
      emptyManager.onSessionSelected =
          (session) => firstSelection.add(session.terminalId);
      emptyManager.restoreSessions([3, 1]);
      expect(
        emptyManager.sessions.map((session) => session.terminalId),
        [1, 3],
      );
      expect(emptyManager.selectedTerminalId, 1);
      expect(firstCreated, [1, 3]);
      expect(firstSelection, [1]);
    });

    test('closeSession releases through callback and ignores duplicate closes',
        () async {
      final completer = Completer<void>();
      final calls = <String>[];
      final selected = <int>[];
      final manager = TerminalSessionManager(initialTerminalIds: [0, 1]);
      manager.onSessionClose = (session, closeRemote) async {
        calls.add('${session.terminalId}:$closeRemote');
        await completer.future;
      };
      manager.onSessionSelected = (session) => selected.add(session.terminalId);

      final first = manager.closeSession(1, closeRemote: false);
      final duplicate = manager.closeSession(1);
      await Future<void>.delayed(Duration.zero);

      expect(manager.sessions.map((session) => session.terminalId), [0]);
      expect(manager.selectedTerminalId, 0);
      expect(calls, ['1:false']);
      expect(selected, isEmpty);

      completer.complete();
      await Future.wait([first, duplicate]);
      expect(calls, ['1:false']);
    });

    test('reconnect keeps session metadata and selects target', () async {
      final reconnect = <int>[];
      final manager = TerminalSessionManager(initialTerminalIds: [0, 1]);
      manager.onSessionReconnect = (session) async {
        reconnect.add(session.terminalId);
      };

      await manager.reconnectSession(1);
      expect(manager.selectedTerminalId, 1);
      expect(manager.sessions.map((session) => session.terminalId), [0, 1]);
      expect(reconnect, [1]);
    });

    test('closeAllSessions releases every session once', () async {
      final closed = <int>[];
      final manager = TerminalSessionManager(initialTerminalIds: [0, 2, 5]);
      manager.onSessionClose = (session, closeRemote) async {
        expect(closeRemote, isFalse);
        closed.add(session.terminalId);
      };

      await manager.closeAllSessions(closeRemote: false);
      expect(manager.isEmpty, isTrue);
      expect(manager.selectedTerminalId, isNull);
      expect(closed..sort(), [0, 2, 5]);
    });
  });

  group('TerminalSessionPanel', () {
    testWidgets('shows sessions and handles switch, new, reconnect and close',
        (tester) async {
      final events = <String>[];
      final manager = TerminalSessionManager(
        initialTerminalIds: [0, 1],
        labelBuilder: (id) => 'Shell $id',
      );
      manager.onSessionClose = (session, closeRemote) async {
        events.add('close:${session.terminalId}:$closeRemote');
      };
      manager.onSessionReconnect = (session) async {
        events.add('reconnect:${session.terminalId}');
      };

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: TerminalSessionPanel(manager: manager),
          ),
        ),
      ));

      expect(find.byKey(terminalSessionPanelKey), findsOneWidget);
      expect(find.byKey(terminalSessionItemKey(0)), findsOneWidget);
      expect(find.byKey(terminalSessionItemKey(1)), findsOneWidget);
      expect(find.text('Shell 0'), findsOneWidget);
      expect(find.text('Shell 1'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);

      await tester.tap(find.text('Shell 1'));
      await tester.pump();
      expect(manager.selectedTerminalId, 1);

      await tester.tap(find.byKey(terminalSessionNewButtonKey));
      await tester.pump();
      expect(manager.selectedTerminalId, 2);
      expect(find.text('Shell 2'), findsOneWidget);

      await tester.tap(find.byKey(terminalSessionReconnectKey(0)));
      await tester.pump();
      expect(manager.selectedTerminalId, 0);
      expect(events, contains('reconnect:0'));

      await tester.tap(find.byKey(terminalSessionCloseKey(1)));
      await tester.pump();
      expect(manager.contains(1), isFalse);
      expect(find.byKey(terminalSessionItemKey(1)), findsNothing);
      expect(events, contains('close:1:true'));
    });

    testWidgets('custom callbacks override default manager actions',
        (tester) async {
      final events = <String>[];
      final manager = TerminalSessionManager(initialTerminalIds: [0]);

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: TerminalSessionPanel(
            manager: manager,
            onNewSession: () => events.add('new'),
            onSelectSession: (session) =>
                events.add('select:${session.terminalId}'),
            onReconnectSession: (session) async =>
                events.add('reconnect:${session.terminalId}'),
            onCloseSession: (session) async =>
                events.add('close:${session.terminalId}'),
          ),
        ),
      ));

      await tester.tap(find.byKey(terminalSessionNewButtonKey));
      await tester.tap(find.text('Terminal #0'));
      await tester.tap(find.byKey(terminalSessionReconnectKey(0)));
      await tester.tap(find.byKey(terminalSessionCloseKey(0)));
      await tester.pump();

      expect(events, ['new', 'select:0', 'reconnect:0', 'close:0']);
      expect(manager.sessions.single.terminalId, 0);
      expect(manager.selectedTerminalId, 0);
    });
  });

  group('session id lifecycle', () {
    test('closing id is not reused until close completes', () async {
      final completer = Completer<void>();
      final manager = TerminalSessionManager(initialTerminalIds: [0]);
      manager.onSessionClose = (session, closeRemote) => completer.future;

      final second = manager.createSession();
      expect(second.terminalId, 1);

      final closing = manager.closeSession(0, closeRemote: false);
      expect(manager.contains(0), isFalse);
      expect(manager.allocateTerminalId(), 2);
      expect(manager.restoreSessions([0]), isEmpty);

      final createdWhileClosing = manager.createSession(terminalId: 0);
      expect(createdWhileClosing.terminalId, 2);

      completer.complete();
      await closing;
      expect(manager.allocateTerminalId(), 0);
    });
  });
}
