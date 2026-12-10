@IsTest
private class AccountDocSyncHandlerTest {
  @TestSetup
  static void setup() {
    Id branchRtId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName()
      .get('Branch')
      .getRecordTypeId();
    Account acc = new Account(
      Name = 'Test Account DocSync',
      Country__c = 'IN',
      RecordTypeId = branchRtId
    );
    insert acc;

    Id rtId = Schema.SObjectType.Opportunity.getRecordTypeInfosByDeveloperName()
      .get('Existing_Product_Accessories')
      .getRecordTypeId();

    Opportunity opp = new Opportunity(
      Name = 'Test Opp DocSync',
      AccountId = acc.Id,
      RecordTypeId = rtId,
      StageName = 'Prospect',
      Status__c = 'Gathering Inputs',
      CloseDate = Date.today().addDays(30)
    );
    insert opp;
  }

  @IsTest
  static void testAccountDocSyncsToOpportunity() {
    Account acc = [
      SELECT Id
      FROM Account
      WHERE Name = 'Test Account DocSync'
      LIMIT 1
    ];
    List<Opportunity> opps = [
      SELECT Id
      FROM Opportunity
      WHERE AccountId = :acc.Id
    ];
    System.assert(!opps.isEmpty(), 'Opportunity should exist from TestSetup');
    Opportunity opp = opps[0];

    ContentVersion cv = new ContentVersion(
      Title = 'Test Doc',
      PathOnClient = 'TestDoc.pdf',
      VersionData = Blob.valueOf('test content'),
      FirstPublishLocationId = acc.Id
    );

    Test.startTest();
    insert cv;
    Test.stopTest();

    List<ContentDocumentLink> oppLinks = [
      SELECT Id, ContentDocumentId
      FROM ContentDocumentLink
      WHERE LinkedEntityId = :opp.Id
    ];
    System.assert(
      !oppLinks.isEmpty(),
      'Account doc should sync to Opportunity'
    );
  }

  private static Integer oppLinkCount(Id oppId, String titlePrefix) {
    String pattern = titlePrefix + '%';
    return [
      SELECT COUNT()
      FROM ContentDocumentLink
      WHERE LinkedEntityId = :oppId AND ContentDocument.Title LIKE :pattern
    ];
  }

  private static ContentVersion newDoc(String title, Id accId, String docType) {
    return new ContentVersion(
      Title = title,
      PathOnClient = title + '.pdf',
      VersionData = Blob.valueOf('content ' + title),
      FirstPublishLocationId = accId,
      ContentVersion__c = docType
    );
  }

  // acc-20: confidential typed file stays on the Account
  @IsTest
  static void testConfidentialTypedDocNotSyncedToOpportunity() {
    Account acc = [
      SELECT Id
      FROM Account
      WHERE Name = 'Test Account DocSync'
      LIMIT 1
    ];
    Opportunity opp = [
      SELECT Id
      FROM Opportunity
      WHERE AccountId = :acc.Id
      LIMIT 1
    ];

    Test.startTest();
    insert newDoc('Conf W9', acc.Id, 'W-9');
    Test.stopTest();

    Assert.areEqual(
      0,
      oppLinkCount(opp.Id, 'Conf W9'),
      'W-9 must not link to the Opportunity'
    );
    Assert.areEqual(
      1,
      [
        SELECT COUNT()
        FROM ContentDocumentLink
        WHERE LinkedEntityId = :acc.Id AND ContentDocument.Title = 'Conf W9'
      ],
      'W-9 stays on the Account'
    );
  }

  // acc-29: Resale Certificate, Sales & Use Tax and Legal Document also stay on the Account
  @IsTest
  static void testAcc29ConfidentialTypesNotSyncedToOpportunity() {
    Account acc = [
      SELECT Id
      FROM Account
      WHERE Name = 'Test Account DocSync'
      LIMIT 1
    ];
    Opportunity opp = [
      SELECT Id
      FROM Opportunity
      WHERE AccountId = :acc.Id
      LIMIT 1
    ];

    Test.startTest();
    insert new List<ContentVersion>{
      newDoc('Acc29 Resale', acc.Id, 'Resale Certificate'),
      newDoc('Acc29 Tax', acc.Id, 'Sales & Use Tax'),
      newDoc('Acc29 Legal', acc.Id, 'Legal Document')
    };
    Test.stopTest();

    Assert.areEqual(0, oppLinkCount(opp.Id, 'Acc29 '), 'acc-29 types must not link to the Opportunity');
    Assert.areEqual(
      3,
      [
        SELECT COUNT()
        FROM ContentDocumentLink
        WHERE LinkedEntityId = :acc.Id AND ContentDocument.Title LIKE 'Acc29 %'
      ],
      'all three stay on the Account'
    );
  }

  // regression: untyped file still syncs
  @IsTest
  static void testUntypedDocStillSyncedToOpportunity() {
    Account acc = [
      SELECT Id
      FROM Account
      WHERE Name = 'Test Account DocSync'
      LIMIT 1
    ];
    Opportunity opp = [
      SELECT Id
      FROM Opportunity
      WHERE AccountId = :acc.Id
      LIMIT 1
    ];

    Test.startTest();
    insert newDoc('Untyped Doc', acc.Id, null);
    Test.stopTest();

    Assert.areEqual(
      1,
      oppLinkCount(opp.Id, 'Untyped Doc'),
      'Untyped doc should link to the Opportunity'
    );
  }

  @IsTest
  static void testNonConfidentialTypedDocSyncedToOpportunity() {
    Account acc = [
      SELECT Id
      FROM Account
      WHERE Name = 'Test Account DocSync'
      LIMIT 1
    ];
    Opportunity opp = [
      SELECT Id
      FROM Opportunity
      WHERE AccountId = :acc.Id
      LIMIT 1
    ];

    Test.startTest();
    insert newDoc('Typed Other', acc.Id, 'Other');
    Test.stopTest();

    Assert.areEqual(
      1,
      oppLinkCount(opp.Id, 'Typed Other'),
      'Other type should link to the Opportunity'
    );
  }

  // bulk: 251 Account links in ONE DML cross the 200-record trigger chunk; every 3rd file is confidential.
  // Files are created unlinked first (inserting ContentVersions with FirstPublishLocationId fires the
  // link trigger once per file, which would test the platform, not the handler's bulk path).
  @IsTest
  static void testBulkMixedDocsOnlyNonConfidentialSynced() {
    Account acc = [
      SELECT Id
      FROM Account
      WHERE Name = 'Test Account DocSync'
      LIMIT 1
    ];
    Opportunity opp = [
      SELECT Id
      FROM Opportunity
      WHERE AccountId = :acc.Id
      LIMIT 1
    ];

    List<ContentVersion> docs = new List<ContentVersion>();
    Integer expectedLinked = 0;
    for (Integer i = 0; i < 251; i++) {
      Boolean confidential = Math.mod(i, 3) == 0;
      if (!confidential) {
        expectedLinked++;
      }
      docs.add(newDoc('Bulk ' + i, null, confidential ? 'W-9' : null));
    }
    insert docs;

    List<ContentDocumentLink> accountLinks = new List<ContentDocumentLink>();
    for (ContentVersion version : [
      SELECT ContentDocumentId
      FROM ContentVersion
      WHERE Id IN :docs
    ]) {
      accountLinks.add(
        new ContentDocumentLink(
          ContentDocumentId = version.ContentDocumentId,
          LinkedEntityId = acc.Id,
          ShareType = 'V',
          Visibility = 'AllUsers'
        )
      );
    }

    Test.startTest();
    insert accountLinks;
    Test.stopTest();

    Assert.areEqual(
      expectedLinked,
      oppLinkCount(opp.Id, 'Bulk '),
      'Only untyped docs should link to the Opportunity'
    );
    Assert.areEqual(
      251,
      [
        SELECT COUNT()
        FROM ContentDocumentLink
        WHERE LinkedEntityId = :acc.Id AND ContentDocument.Title LIKE 'Bulk %'
      ],
      'All 251 docs stay on the Account'
    );
  }

  @IsTest
  static void testOpportunityDocDoesNotSyncToAccount() {
    Account acc = [
      SELECT Id
      FROM Account
      WHERE Name = 'Test Account DocSync'
      LIMIT 1
    ];
    List<Opportunity> opps = [
      SELECT Id
      FROM Opportunity
      WHERE AccountId = :acc.Id
    ];
    System.assert(!opps.isEmpty(), 'Opportunity should exist from TestSetup');
    Opportunity opp = opps[0];

    ContentVersion cv = new ContentVersion(
      Title = 'Opp Only Doc',
      PathOnClient = 'OppDoc.pdf',
      VersionData = Blob.valueOf('opp content'),
      FirstPublishLocationId = opp.Id
    );

    Test.startTest();
    insert cv;
    Test.stopTest();

    List<ContentDocumentLink> accLinks = [
      SELECT Id, ContentDocumentId
      FROM ContentDocumentLink
      WHERE LinkedEntityId = :acc.Id AND ContentDocument.Title = 'Opp Only Doc'
    ];
    System.assert(
      accLinks.isEmpty(),
      'Opportunity doc should NOT sync back to Account'
    );
  }

  @IsTest
  static void testPreventCustomerDocDeletion() {
    AccountDocSyncHandler.adminOverride = false;
    Account acc = approvedAccount(null);

    ContentVersion cv = new ContentVersion(
      Title = 'Customer Drawing',
      PathOnClient = 'Drawing.pdf',
      VersionData = Blob.valueOf('drawing content'),
      FirstPublishLocationId = acc.Id
    );
    insert cv;

    Id docId = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :cv.Id]
    .ContentDocumentId;

    Test.startTest();
    try {
      delete [SELECT Id FROM ContentDocument WHERE Id = :docId];
      System.assert(false, 'Should have thrown an error preventing deletion');
    } catch (DmlException e) {
      System.assert(
        e.getMessage().contains('cannot be deleted'),
        'Error should mention deletion prevention'
      );
    }
    Test.stopTest();
  }

  @IsTest
  static void adminCanDeleteCustomerDoc() {
    AccountDocSyncHandler.adminOverride = true;
    Account acc = [
      SELECT Id
      FROM Account
      WHERE Name = 'Test Account DocSync'
      LIMIT 1
    ];
    ContentVersion cv = new ContentVersion(
      Title = 'Admin Deletes',
      PathOnClient = 'AdminDeletes.pdf',
      VersionData = Blob.valueOf('content'),
      FirstPublishLocationId = acc.Id
    );
    insert cv;
    Id docId = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :cv.Id]
    .ContentDocumentId;

    Test.startTest();
    Database.DeleteResult result = Database.delete(docId, false);
    Test.stopTest();

    Assert.isTrue(result.isSuccess(), String.valueOf(result.getErrors()));
    Assert.areEqual(
      0,
      [SELECT COUNT() FROM ContentDocument WHERE Id = :docId],
      'Admin deleted the Account file'
    );
  }

  @IsTest
  static void docOnUnapprovedAccountCanBeDeleted() {
    AccountDocSyncHandler.adminOverride = false;
    Account acc = [
      SELECT Id
      FROM Account
      WHERE Name = 'Test Account DocSync'
      LIMIT 1
    ];
    Id docId = accountDoc(acc.Id);

    Test.startTest();
    Database.DeleteResult result = Database.delete(docId, false);
    Test.stopTest();

    Assert.isTrue(result.isSuccess(), String.valueOf(result.getErrors()));
  }

  @IsTest
  static void approverCanDeleteDocOnApprovedAccount() {
    AccountDocSyncHandler.adminOverride = false;
    Account acc = approvedAccount(UserInfo.getUserId());
    Id docId = accountDoc(acc.Id);

    Test.startTest();
    Database.DeleteResult result = Database.delete(docId, false);
    Test.stopTest();

    Assert.isTrue(result.isSuccess(), String.valueOf(result.getErrors()));
  }

  private static Account approvedAccount(Id approverId) {
    Account acc = new Account(
      Name = 'Approved Account DocSync',
      Country__c = 'IN',
      RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName()
        .get('Branch')
        .getRecordTypeId(),
      Approval_Status__c = 'Approved',
      Approver_1__c = approverId
    );
    insert acc;
    return acc;
  }

  private static Id accountDoc(Id accountId) {
    ContentVersion cv = new ContentVersion(
      Title = 'Account Doc',
      PathOnClient = 'AccountDoc.pdf',
      VersionData = Blob.valueOf('content'),
      FirstPublishLocationId = accountId
    );
    insert cv;
    return [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :cv.Id]
    .ContentDocumentId;
  }

  @IsTest
  static void isSystemAdminFollowsProfile() {
    AccountDocSyncHandler.adminOverride = null;
    User admin = testUser('System Administrator', 'dsadm');
    User standard = testUser('Standard User', 'dsstd');
    insert new List<User>{ admin, standard };

    Boolean adminResult;
    Boolean standardResult;
    System.runAs(admin) {
      adminResult = AccountDocSyncHandler.isSystemAdmin();
    }
    System.runAs(standard) {
      standardResult = AccountDocSyncHandler.isSystemAdmin();
    }
    Assert.isTrue(adminResult, 'System Administrator profile is admin');
    Assert.isFalse(standardResult, 'Standard User profile is not admin');
  }

  private static User testUser(String profileName, String alias) {
    return new User(
      ProfileId = [SELECT Id FROM Profile WHERE Name = :profileName LIMIT 1]
      .Id,
      Username = alias + System.currentTimeMillis() + '@example.com',
      Email = alias + '@example.com',
      LastName = alias,
      Alias = alias,
      TimeZoneSidKey = 'GMT',
      LocaleSidKey = 'en_US',
      EmailEncodingKey = 'UTF-8',
      LanguageLocaleKey = 'en_US'
    );
  }
}