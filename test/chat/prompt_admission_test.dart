import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/prompt_admission.dart';

void main() {
  group('PromptAdmission.fromJson', () {
    test('reads an AdmissionStatus as the gateway sends it', () {
      final admission = PromptAdmission.fromJson({
        'admission_id': 'adm-1',
        'ref': {'profile_id': 'default', 'session_id': 'sess-1'},
        'sequence': 4,
        'status': 'queued',
        'outcome': null,
        'authority_epoch': 2,
        'execution_generation': 7,
        'input_id': 'input-1',
      });

      expect(admission, isNotNull);
      expect(admission!.admissionId, 'adm-1');
      expect(admission.sequence, 4);
      expect(admission.state, AdmissionState.queued);
      expect(admission.isQueued, isTrue);
      expect(admission.outcome, isNull);
      expect(admission.executionGeneration, 7);
      expect(admission.inputId, 'input-1');
    });

    test('a status without an id is not an admission', () {
      expect(
        PromptAdmission.fromJson({'sequence': 1, 'status': 'queued'}),
        isNull,
      );
    });

    test('a status it cannot act on is not an admission', () {
      expect(
        PromptAdmission.fromJson({
          'admission_id': 'adm-1',
          'sequence': 1,
          'status': 'paused',
        }),
        isNull,
      );
    });

    test('a sequence that is not an integer is not an admission', () {
      expect(
        PromptAdmission.fromJson({
          'admission_id': 'adm-1',
          'sequence': '1',
          'status': 'queued',
        }),
        isNull,
      );
    });

    test('an unknown outcome is kept and the admission still reads', () {
      final admission = PromptAdmission.fromJson({
        'admission_id': 'adm-1',
        'sequence': 2,
        'status': 'terminal',
        'outcome': 'compacted',
      });

      expect(admission!.isTerminal, isTrue);
      expect(admission.outcome, 'compacted');
      expect(admission.foldedIntoRunningTurn, isFalse);
    });

    test('a steered admission has no reply of its own', () {
      final admission = PromptAdmission.fromJson({
        'admission_id': 'adm-1',
        'sequence': 2,
        'status': 'terminal',
        'outcome': 'steered',
      });

      expect(admission!.foldedIntoRunningTurn, isTrue);
    });

    test('an unknown admission says so', () {
      final admission = PromptAdmission.fromJson({
        'admission_id': 'adm-1',
        'sequence': 2,
        'status': 'unknown',
        'execution_generation': 3,
      });

      expect(admission!.isUnknown, isTrue);
      expect(admission.executionGeneration, 3);
    });
  });

  group('PromptAdmission.pendingFrom', () {
    test('orders the snapshot rows by sequence', () {
      final rows = PromptAdmission.pendingFrom([
        {'admission_id': 'b', 'sequence': 2, 'status': 'queued'},
        {'admission_id': 'c', 'sequence': 3, 'status': 'unknown'},
        {'admission_id': 'a', 'sequence': 1, 'status': 'started'},
      ]);

      expect(rows.map((row) => row.admissionId), ['a', 'b', 'c']);
    });

    test('skips a row that is not an admission', () {
      final rows = PromptAdmission.pendingFrom([
        {'admission_id': 'a', 'sequence': 1, 'status': 'queued'},
        {'nonsense': true},
        'a string',
      ]);

      expect(rows.map((row) => row.admissionId), ['a']);
    });

    test('a snapshot without a pending list has no rows', () {
      expect(PromptAdmission.pendingFrom(null), isEmpty);
      expect(PromptAdmission.pendingFrom({'pending': []}), isEmpty);
    });
  });
}
