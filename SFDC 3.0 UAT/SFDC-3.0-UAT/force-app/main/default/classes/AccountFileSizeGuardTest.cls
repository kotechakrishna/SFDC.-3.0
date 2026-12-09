@isTest
private class AccountFileSizeGuardTest {
  private static final Blob SMALL = Blob.valueOf('12345'); // 5 bytes
  private static final Blob CONTENT = Blob.valueOf('0123456789-0123456789'); // 21 bytes
  private static final String BLOCK_FRAGMENT = 'SAP cannot receive larger files';

  @testSetup
  static void setup() {
    insert new Account(
      Name = 'File Guard Co',
      Country__c = 'IN',
      RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName()
        .get('Parent_Entity')
        .getRecordTypeId()
    );
  }

  private static Id accountId() {
    return [SELECT Id FROM Account WHERE Name = 'File Guard Co' LIMIT 1].Id;
  }

  private static ContentVersion newFile(
    Id locationId,
    String title,
    Blob data
  ) {
    return new ContentVersion(
      Title = title,
      PathOnClient = title + '.pdf',
      VersionData = data,
      FirstPublishLocationId = locationId
    );
  }

  private static Blob bytes(Integer size) {
    return Blob.valueOf('x'.repeat(size));
  }

  private static Integer versionCount(String title) {
    return [SELECT COUNT() FROM ContentVersion WHERE Title = :title];
  }

  @isTest
  static void defaultLimitIsThreeMb() {
    AccountFileSizeGuard.limitOverride = null;
    Assert.areEqual(3 * 1024 * 1024, AccountSapSyncCheck.MAX_FILE_BYTES);
  }

  // AC3
  @isTest
  static void largeUploadOnAccountIsBlockedAndNothingStored() {
    AccountDocSyncHandler.adminOverride = false; // non-admin: the limit applies
    Id accId = accountId();
    AccountFileSizeGuard.limitOverride = 10;
    Test.startTest();
    Database.SaveResult result = Database.insert(
      newFile(accId, 'Blocked One', CONTENT),
      false
    );
    Test.stopTest();

    Assert.isFalse(result.isSuccess(), 'Over-limit file must be blocked');
    Assert.isTrue(
      result.getErrors()[0].getMessage().contains(BLOCK_FRAGMENT),
      result.getErrors()[0].getMessage()
    );
    Assert.areEqual(0, versionCount('Blocked One'), 'No version stored');
    Assert.areEqual(
      0,
      [SELECT COUNT() FROM ContentDocumentLink WHERE LinkedEntityId = :accId],
      'No link to the Account stored'
    );
  }

  // AC3: error shows actual and max size in MB (1 MB limit, 2 MB file: 6 MB heap is enough)
  @isTest
  static void blockMessageShowsActualAndMaxMb() {
    AccountDocSyncHandler.adminOverride = false; // non-admin: the limit applies
    AccountFileSizeGuard.limitOverride = 1024 * 1024;
    Database.SaveResult result = Database.insert(
      newFile(accountId(), 'Two MB', bytes(2 * 1024 * 1024)),
      false
    );
    Assert.isFalse(result.isSuccess(), 'A 2 MB file exceeds a 1 MB limit');
    String message = result.getErrors()[0].getMessage();
    Assert.isTrue(message.contains('This file is 2.0 MB'), message);
    Assert.isTrue(message.contains('at most 1.0 MB'), message);
  }

  // AC3: exactly at the limit is allowed, one byte over is not
  @isTest
  static void boundaryAtLimitAllowedOneOverBlocked() {
    AccountDocSyncHandler.adminOverride = false; // non-admin: the limit applies
    Id accId = accountId();
    AccountFileSizeGuard.limitOverride = 1000;
    Database.SaveResult atLimit = Database.insert(
      newFile(accId, 'At Limit', bytes(1000)),
      false
    );
    Database.SaveResult over = Database.insert(
      newFile(accId, 'Over Limit', bytes(1001)),
      false
    );
    Assert.isTrue(atLimit.isSuccess(), String.valueOf(atLimit.getErrors()));
    Assert.isFalse(over.isSuccess(), 'One byte over the limit is blocked');
    Assert.areEqual(1, versionCount('At Limit'));
    Assert.areEqual(0, versionCount('Over Limit'));
  }

  // AC3
  @isTest
  static void fileWithinLimitIsAllowed() {
    AccountFileSizeGuard.limitOverride = 1000;
    Database.SaveResult result = Database.insert(
      newFile(accountId(), 'Within', CONTENT),
      false
    );
    Assert.isTrue(result.isSuccess(), String.valueOf(result.getErrors()));
  }

  // AC3: real (3 MB) limit applies when no override is set
  @isTest
  static void realLimitAllowsNormalFiles() {
    AccountFileSizeGuard.limitOverride = null;
    Database.SaveResult result = Database.insert(
      newFile(accountId(), 'Normal', CONTENT),
      false
    );
    Assert.isTrue(result.isSuccess(), String.valueOf(result.getErrors()));
  }

  // AC3: new version of an Account-linked file
  @isTest
  static void largeNewVersionOfAccountFileIsBlocked() {
    AccountDocSyncHandler.adminOverride = false; // non-admin: the limit applies
    AccountFileSizeGuard.limitOverride = 1000;
    ContentVersion first = newFile(accountId(), 'Versioned', CONTENT);
    insert first;
    Id docId = [
      SELECT ContentDocumentId
      FROM ContentVersion
      WHERE Id = :first.Id
    ]
    .ContentDocumentId;

    AccountFileSizeGuard.limitOverride = 10;
    Database.SaveResult result = Database.insert(
      new ContentVersion(
        Title = 'Versioned v2',
        PathOnClient = 'Versioned.pdf',
        VersionData = CONTENT,
        ContentDocumentId = docId
      ),
      false
    );
    Assert.isFalse(result.isSuccess(), 'Over-limit new version is blocked');
    Assert.isTrue(
      result.getErrors()[0].getMessage().contains(BLOCK_FRAGMENT),
      result.getErrors()[0].getMessage()
    );
    Assert.areEqual(
      1,
      [SELECT COUNT() FROM ContentVersion WHERE ContentDocumentId = :docId],
      'Only the original version remains'
    );
  }

  // AC3: non-Account files are unaffected
  @isTest
  static void largeFileNotOnAccountIsAllowed() {
    AccountFileSizeGuard.limitOverride = 10;
    Database.SaveResult result = Database.insert(
      newFile(null, 'Private', CONTENT),
      false
    );
    Assert.isTrue(result.isSuccess(), String.valueOf(result.getErrors()));
  }

  // AC3: parent is another object type (the user's own record)
  @isTest
  static void largeFileOnNonAccountParentIsAllowed() {
    AccountFileSizeGuard.limitOverride = 10;
    Database.SaveResult result = Database.insert(
      newFile(UserInfo.getUserId(), 'User Parent', CONTENT),
      false
    );
    Assert.isTrue(result.isSuccess(), String.valueOf(result.getErrors()));
  }

  // AC3: large new version of a file that is not on an Account is allowed
  @isTest
  static void largeNewVersionOfNonAccountFileIsAllowed() {
    AccountFileSizeGuard.limitOverride = 1000;
    ContentVersion first = newFile(null, 'Private Versioned', CONTENT);
    insert first;
    Id docId = [
      SELECT ContentDocumentId
      FROM ContentVersion
      WHERE Id = :first.Id
    ]
    .ContentDocumentId;

    AccountFileSizeGuard.limitOverride = 10;
    Database.SaveResult result = Database.insert(
      new ContentVersion(
        Title = 'Private Versioned v2',
        PathOnClient = 'Private.pdf',
        VersionData = CONTENT,
        ContentDocumentId = docId
      ),
      false
    );
    Assert.isTrue(result.isSuccess(), String.valueOf(result.getErrors()));
  }

  // AC3: 251 versions in one insert cross the 200 chunk boundary and hit the `continue` branch.
  // Rows 0-2 = small on Account, 3-5 = large on Account (blocked), 6-250 = large, no parent.
  // Only 6 rows are Account-linked: each Account file upload fires ContentDocumentLinkTrigger
  // (AccountDocSyncHandler) on its own with ~4 SOQL, so more would hit the 100-query limit.
  @isTest
  static void bulkMixedVersionsOnlyLargeAccountFilesBlocked() {
    AccountDocSyncHandler.adminOverride = false; // non-admin: the limit applies
    Id accId = accountId();
    AccountFileSizeGuard.limitOverride = 10;
    List<ContentVersion> versions = new List<ContentVersion>();
    for (Integer i = 0; i < 251; i++) {
      versions.add(
        newFile(i < 6 ? accId : null, 'Bulk ' + i, i < 3 ? SMALL : CONTENT)
      );
    }

    Test.startTest();
    List<Database.SaveResult> results = Database.insert(versions, false);
    Test.stopTest();

    Integer expectedBlocked = 0;
    for (Integer i = 0; i < 251; i++) {
      Boolean shouldBlock = i >= 3 && i < 6;
      if (shouldBlock) {
        expectedBlocked++;
      }
      Assert.areEqual(
        !shouldBlock,
        results[i].isSuccess(),
        'Row ' + i + ': ' + String.valueOf(results[i].getErrors())
      );
    }
    Assert.areEqual(3, expectedBlocked, 'Rows 3-5 are the large Account files');
    Assert.areEqual(
      251 - expectedBlocked,
      [SELECT COUNT() FROM ContentVersion WHERE Title LIKE 'Bulk %'],
      'Only the allowed versions are stored'
    );
  }

  // AC4: the guard skips REST, SOAP and Bulk API contexts
  @isTest
  static void apiContextsAreSkipped() {
    Assert.isTrue(AccountFileSizeGuard.isApiContext(Quiddity.REST));
    Assert.isTrue(AccountFileSizeGuard.isApiContext(Quiddity.SOAP));
    Assert.isTrue(AccountFileSizeGuard.isApiContext(Quiddity.BULK_API));
  }

  // AC4: UI / test / async contexts are still guarded
  @isTest
  static void nonApiContextsAreGuarded() {
    Assert.isFalse(AccountFileSizeGuard.isApiContext(Quiddity.AURA));
    Assert.isFalse(AccountFileSizeGuard.isApiContext(Quiddity.RUNTEST_SYNC));
    Assert.isFalse(AccountFileSizeGuard.isApiContext(Quiddity.QUEUEABLE));
  }

  // Admins (System Administrator profile) may add Account files over the limit
  @isTest
  static void adminCanAddLargeAccountFile() {
    AccountDocSyncHandler.adminOverride = true;
    AccountFileSizeGuard.limitOverride = 10;
    Database.SaveResult result = Database.insert(
      newFile(accountId(), 'Admin Large', CONTENT),
      false
    );
    Assert.isTrue(result.isSuccess(), String.valueOf(result.getErrors()));
    Assert.areEqual(1, versionCount('Admin Large'));
  }
}