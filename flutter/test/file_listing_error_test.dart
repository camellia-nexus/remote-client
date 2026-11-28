import 'package:camellia_remote_app/models/file_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

void main() {
  FileFetcher newFetcher() =>
      FileFetcher(() => const UuidValue.fromNamespace(Namespace.nil));

  test('cancelled transfers retain partial progress after a late completion', () async {
    final controller = JobController(
      () => const UuidValue.fromNamespace(Namespace.nil),
      () => null,
    );
    final job = JobProgress()
      ..id = 1
      ..type = JobType.transfer
      ..state = JobState.done
      ..err = 'cancel'
      ..fileCount = 4
      ..finishedSize = 120
      ..totalSize = 1000
      ..recvJobRes = true;
    controller.jobTable.add(job);
    expect(job.effectiveFinishedSize, 120);
    expect(job.percent, 0.12);
    expect(job.getStatus(), contains('1/4 files'));

    await controller.jobDone({'id': '1', 'file_num': '3'});
    expect(job.finishedSize, 120);
    expect(job.percent, 0.12);
    expect(job.err, 'cancel');

    job.err = '';
    await controller.jobDone({'id': '1', 'file_num': '3'});
    expect(job.effectiveFinishedSize, 1000);
    expect(job.percent, 1);
  });

  test(
    'directory listing error completes only the matching path task',
    () async {
      final fetcher = newFetcher();
      final failed = fetcher.registerReadTask(false, '/requested');
      final untouched = fetcher.registerReadTask(false, '/other');
      final expectation = expectLater(failed, throwsA('permission denied'));

      fetcher.tryCompleteListingTaskWithError(
        '/requested',
        'permission denied',
        false,
      );

      await expectation;
      expect(fetcher.remoteTasks.containsKey('/requested'), isFalse);
      expect(fetcher.remoteTasks.containsKey('/other'), isTrue);
      final untouchedExpectation = expectLater(untouched, throwsA('cleanup'));
      fetcher.tryCompleteListingTaskWithError('/other', 'cleanup', false);
      await untouchedExpectation;
    },
  );

  test('empty-directory error is isolated from normal listing tasks', () async {
    final fetcher = newFetcher();
    final normal = fetcher.registerReadTask(false, '/same');
    final emptyDirs = fetcher.registerReadEmptyDirsTask(false, '/same');
    final expectation = expectLater(emptyDirs, throwsA('scan failed'));

    fetcher.tryCompleteListingTaskWithError('/same', 'scan failed', true);

    await expectation;
    expect(fetcher.remoteEmptyDirsTasks.containsKey('/same'), isFalse);
    expect(fetcher.remoteTasks.containsKey('/same'), isTrue);
    final normalExpectation = expectLater(normal, throwsA('cleanup'));
    fetcher.tryCompleteListingTaskWithError('/same', 'cleanup', false);
    await normalExpectation;
  });
}
