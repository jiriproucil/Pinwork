import 'repository.dart';

/// Bind dialogs to the company and local data they were opened for.
class Workspace {
  Workspace(Repository repo)
    : companyId = repo.companyId,
      generation = repo.restoreGeneration;

  final String companyId;
  final int generation;

  bool matches(Repository repo) =>
      companyId == repo.companyId && generation == repo.restoreGeneration;

  void check(Repository repo) {
    if (!matches(repo)) {
      throw ValidationError('Firma nebo data se změnily. Otevřete okno znovu.');
    }
  }
}
