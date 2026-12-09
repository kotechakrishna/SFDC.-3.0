@isTest
private class AccountSapSyncCheckTest {
  private static final String SALES_USERNAME = 'sapsync.sales@acc52test.invalid';
  private static final String NO_ACCESS_USERNAME = 'sapsync.none@acc52test.invalid';

  // Users + permission set in their own runAs context so the later Account DML is not a MIXED_DML
  @testSetup
  static void setup() {
    System.runAs(new User(Id = UserInfo.getUserId())) {
      Profile sales = [
        SELECT Id
        FROM Profile
        WHERE Name = 'PGP Minimum Access Profile'
        LIMIT 1
      ];
      Profile none = [
        SELECT Id
        FROM Profile
        WHERE Name = 'Minimum Access - Salesforce'
        LIMIT 1
      ];
      insert new List<User>{
        newUser(sales.Id, SALES_USERNAME, 'ssales'),
        newUser(none.Id, NO_ACCESS_USERNAME, 'snone')
      };
      User salesUser = [
        SELECT Id
        FROM User
        WHERE Username = :SALES_USERNAME
      ];
      insert new PermissionSetAssignment(
        AssigneeId = salesUser.Id,
        PermissionSetId = [
          SELECT Id
          FROM PermissionSet
          WHERE Name = 'Account_Field_Access'
          LIMIT 1
        ]
        .Id
      );
    }
  }

  private static User newUser(Id profileId, String username, String alias) {
    return new User(
      ProfileId = profileId,
      Username = username,
      Email = username,
      LastName = 'AccSync',
      Alias = alias,
      TimeZoneSidKey = 'GMT',
      LocaleSidKey = 'en_US',
      EmailEncodingKey = 'UTF-8',
      LanguageLocaleKey = 'en_US'
    );
  }

  private static User userByName(String username) {
    return [SELECT Id FROM User WHERE Username = :username LIMIT 1];
  }

  private static Id recordTypeId(String devName) {
    return Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName()
      .get(devName)
      .getRecordTypeId();
  }

  private static String firstActive(SObjectField field) {
    for (Schema.PicklistEntry entry : field.getDescribe().getPicklistValues()) {
      if (entry.isActive()) {
        return entry.getValue();
      }
    }
    return null;
  }

  private static String lbl(SObjectField field) {
    return field.getDescribe().getLabel();
  }

  // A complete account (in memory): every check passes
  private static Account completeAccount(String recordTypeName) {
    return new Account(
      Name = 'Sync Check Co',
      Record_Type_Name__c = recordTypeName,
      Country__c = 'IN',
      Partner_Function_Grouping__c = firstActive(
        Account.Partner_Function_Grouping__c
      )
    );
  }

  // Saved account with only Name + Country (the SAP-required minimum for an Entity)
  private static Account insertSaved(String recordTypeDevName, Id ownerId) {
    Account acc = new Account(
      Name = 'Sync Saved ' + recordTypeDevName,
      RecordTypeId = recordTypeId(recordTypeDevName),
      Country__c = 'IN',
      OwnerId = ownerId
    );
    insert acc;
    return acc;
  }

  private static void attachFile(Id accId, String fileName, Blob data) {
    attachTypedFile(accId, fileName, data, null);
  }

  private static Id attachTypedFile(
    Id accId,
    String fileName,
    Blob data,
    String docType
  ) {
    ContentVersion cv = new ContentVersion(
      Title = fileName,
      PathOnClient = fileName,
      VersionData = data,
      ContentVersion__c = docType
    );
    insert cv;
    Id docId = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :cv.Id]
    .ContentDocumentId;
    insert new ContentDocumentLink(
      LinkedEntityId = accId,
      ContentDocumentId = docId,
      ShareType = 'V'
    );
    return docId;
  }

  private static Account insertCustomerAql(String rtDevName, Id ownerId) {
    Account acc = new Account(
      Name = 'Sync AQL ' + rtDevName,
      RecordTypeId = recordTypeId(rtDevName),
      Country__c = 'IN',
      OwnerId = ownerId,
      Customer_AQL__c = 'Customer'
    );
    insert acc;
    return acc;
  }

  private static List<String> syncAsSales(Id accId) {
    List<String> problems;
    System.runAs(userByName(SALES_USERNAME)) {
      problems = AccountSapSyncCheck.getSyncProblems(accId);
    }
    return problems;
  }

  private static Boolean isAqlProblem(String problem) {
    return problem.startsWith(
        lbl(Account.Customer_AQL__c) + ' (Account Information): '
      ) && problem.contains('type Customer AQL');
  }

  private static void assertOnlyAqlProblem(List<String> problems, String msg) {
    Assert.areEqual(1, problems.size(), msg + ': ' + String.valueOf(problems));
    Assert.isTrue(isAqlProblem(problems[0]), problems[0]);
  }

  // AC2
  @isTest
  static void completeBranchHasNoProblems() {
    List<String> problems = AccountSapSyncCheck.check(
      completeAccount('Branch'),
      0
    );
    Assert.areEqual(0, problems.size(), String.valueOf(problems));
  }

  // AC2
  @isTest
  static void completeEntityHasNoProblems() {
    List<String> problems = AccountSapSyncCheck.check(
      completeAccount('Entity'),
      0
    );
    Assert.areEqual(0, problems.size(), String.valueOf(problems));
  }

  // AC1: Name is required on every record
  @isTest
  static void emptyNameIsReported() {
    for (String recordType : new List<String>{ 'Entity', 'Branch' }) {
      Account acc = completeAccount(recordType);
      acc.Name = null;
      List<String> problems = AccountSapSyncCheck.check(acc, 0);
      Assert.areEqual(
        1,
        problems.size(),
        recordType + ': ' + String.valueOf(problems)
      );
      Assert.areEqual(
        lbl(Account.Name) +
        ' (Account Information): empty. Enter the account name.',
        problems[0]
      );
    }
  }

  // AC1: Country is required (Country__c is required on insert, so tested on an in-memory record)
  @isTest
  static void emptyCountryIsReported() {
    Account acc = completeAccount('Entity');
    acc.Country__c = null;
    List<String> problems = AccountSapSyncCheck.check(acc, 0);
    Assert.areEqual(1, problems.size(), String.valueOf(problems));
    Assert.areEqual(
      lbl(Account.Country__c) + ' (Branch Address): empty. Pick the country.',
      problems[0]
    );
  }

  // AC1: Partner Function Grouping is required on a Branch; message has no section
  @isTest
  static void branchRequiresPartnerFunctionGrouping() {
    Account acc = completeAccount('Branch');
    acc.Partner_Function_Grouping__c = null;
    List<String> problems = AccountSapSyncCheck.check(acc, 0);
    Assert.areEqual(1, problems.size(), String.valueOf(problems));
    Assert.areEqual(
      lbl(Account.Partner_Function_Grouping__c) +
      ': empty. It is set when the branch is created (New Branch) and is not on the page. Ask your Salesforce admin to fill it.',
      problems[0]
    );
  }

  // AC1/AC2
  @isTest
  static void entityDoesNotNeedPartnerFunctionGrouping() {
    Account acc = completeAccount('Entity');
    acc.Partner_Function_Grouping__c = null;
    Assert.areEqual(0, AccountSapSyncCheck.check(acc, 0).size());
  }

  // AC1: all problems are listed together
  @isTest
  static void multipleProblemsAreAllListed() {
    Account acc = completeAccount('Branch');
    acc.Name = null;
    acc.Country__c = null;
    acc.Partner_Function_Grouping__c = null;
    List<String> problems = AccountSapSyncCheck.check(
      acc,
      AccountSapSyncCheck.MAX_FILE_BYTES + 1
    );
    Assert.areEqual(4, problems.size(), String.valueOf(problems));
    Assert.isTrue(
      problems.contains(
        lbl(Account.Name) +
        ' (Account Information): empty. Enter the account name.'
      ),
      String.valueOf(problems)
    );
    Assert.isTrue(
      problems.contains(
        lbl(Account.Country__c) + ' (Branch Address): empty. Pick the country.'
      ),
      String.valueOf(problems)
    );
  }

  // AC1: everything except Name/Country/PFG(Branch) is no longer checked
  @isTest
  static void otherFieldsAreNoLongerRequired() {
    for (String recordType : new List<String>{ 'Entity', 'Branch' }) {
      Account acc = completeAccount(recordType);
      acc.City__c = null;
      acc.Address_Line_1__c = null;
      acc.Street__c = null;
      acc.House_Number__c = null;
      acc.Search_Term_1__c = null;
      acc.Line_of_Business__c = null;
      acc.Region_SAP__c = null;
      acc.Zip_Postal_Code__c = '23213'; // 5-digit Indian zip: no PIN rule any more
      Assert.areEqual(
        0,
        AccountSapSyncCheck.check(acc, 0).size(),
        recordType + ' with only Name/Country/PFG must have no problems'
      );
    }
  }

  // AC1: section logic of fieldLocation, every branch
  @isTest
  static void fieldLocationSectionLogic() {
    Account entity = completeAccount('Entity');
    Account entityActive = completeAccount('Entity');
    entityActive.Accout_Status__c = 'Active';
    Account branch = completeAccount('Branch');
    branch.Accout_Status__c = 'Draft';
    Account branchActive = completeAccount('Branch');
    branchActive.Accout_Status__c = 'Active';

    for (
      Account acc : new List<Account>{
        entity,
        entityActive,
        branch,
        branchActive
      }
    ) {
      // Name: always Account Information
      Assert.areEqual(
        lbl(Account.Name) + ' (Account Information)',
        AccountSapSyncCheck.fieldLocation(Account.Name, acc)
      );
      // Partner Function Grouping: label only
      Assert.areEqual(
        lbl(Account.Partner_Function_Grouping__c),
        AccountSapSyncCheck.fieldLocation(
          Account.Partner_Function_Grouping__c,
          acc
        )
      );
    }

    // Entity (any status) and non-Active Branch: Branch Address
    for (Account acc : new List<Account>{ entity, entityActive, branch }) {
      Assert.areEqual(
        lbl(Account.Country__c) + ' (Branch Address)',
        AccountSapSyncCheck.fieldLocation(Account.Country__c, acc)
      );
    }
    // Active Branch: Address
    Assert.areEqual(
      lbl(Account.Country__c) + ' (Address)',
      AccountSapSyncCheck.fieldLocation(Account.Country__c, branchActive)
    );
  }

  // AC1: Active Branch problems use the Address section in the full message
  @isTest
  static void activeBranchCountryProblemUsesAddressSection() {
    Account acc = completeAccount('Branch');
    acc.Accout_Status__c = 'Active';
    acc.Country__c = null;
    List<String> problems = AccountSapSyncCheck.check(acc, 0);
    Assert.areEqual(1, problems.size(), String.valueOf(problems));
    Assert.areEqual(
      lbl(Account.Country__c) + ' (Address): empty. Pick the country.',
      problems[0]
    );
  }

  // AC1: over 3 MB fails (exact message), exactly 3 MB passes, null ignored
  @isTest
  static void fileTotalOverLimitIsReportedAndLimitItselfPasses() {
    List<String> over = AccountSapSyncCheck.check(
      completeAccount('Entity'),
      AccountSapSyncCheck.MAX_FILE_BYTES + 1
    );
    Assert.areEqual(1, over.size(), String.valueOf(over));
    Assert.areEqual(
      'Files (Files list on the page): 3.0 MB of PDF/Office files are attached, but SAP accepts at most 3.0 MB. ' +
      'Delete or compress files until the total is under 3.0 MB.',
      over[0]
    );
    Assert.areEqual(
      0,
      AccountSapSyncCheck.check(
          completeAccount('Entity'),
          AccountSapSyncCheck.MAX_FILE_BYTES
        )
        .size(),
      'Exactly at the limit is allowed'
    );
    Assert.areEqual(
      0,
      AccountSapSyncCheck.check(completeAccount('Entity'), null).size(),
      'Null total is ignored'
    );
  }

  // AC1: file names and sizes are appended to the files problem
  @isTest
  static void fileLinesAreAppendedToFilesProblem() {
    List<String> problems = AccountSapSyncCheck.check(
      completeAccount('Entity'),
      5 * 1024 * 1024,
      new List<String>{ 'Big.pdf (3.5 MB)', 'Other.xlsx (1.5 MB)' }
    );
    Assert.areEqual(1, problems.size(), String.valueOf(problems));
    Assert.isTrue(
      problems[0]
        .startsWith(
          'Files (Files list on the page): 5.0 MB of PDF/Office files'
        ),
      problems[0]
    );
    Assert.isTrue(
      problems[0].endsWith(' Files: Big.pdf (3.5 MB), Other.xlsx (1.5 MB).'),
      problems[0]
    );
  }

  // AC1: file lines are only shown when the limit is exceeded
  @isTest
  static void fileLinesIgnoredWithinLimit() {
    List<String> problems = AccountSapSyncCheck.check(
      completeAccount('Entity'),
      1024,
      new List<String>{ 'Small.pdf (0.0 MB)' }
    );
    Assert.areEqual(0, problems.size(), String.valueOf(problems));
  }

  // AC1
  @isTest
  static void toMbFormatsOneDecimal() {
    Assert.areEqual('3.0', AccountSapSyncCheck.toMb(3 * 1024 * 1024));
    Assert.areEqual('1.5', AccountSapSyncCheck.toMb(1572864));
    Assert.areEqual('0.0', AccountSapSyncCheck.toMb(0));
  }

  // AC2: a saved Entity with only Name + Country and a small PDF is OK to send
  @isTest
  static void getSyncProblemsReadsRecordAndFiles() {
    Account acc = insertSaved('Parent_Entity', UserInfo.getUserId());
    attachFile(acc.Id, 'Doc.pdf', Blob.valueOf('small file'));

    Test.startTest();
    List<String> problems = AccountSapSyncCheck.getSyncProblems(acc.Id);
    Test.stopTest();

    Assert.areEqual(0, problems.size(), String.valueOf(problems));
  }

  // AC2
  @isTest
  static void savedAccountWithoutAddressDataReturnsEmptyList() {
    Account acc = insertSaved('Parent_Entity', UserInfo.getUserId());
    List<String> problems = AccountSapSyncCheck.getSyncProblems(acc.Id);
    Assert.areEqual(
      0,
      problems.size(),
      'Only Name/Country are required: ' + String.valueOf(problems)
    );
  }

  // AC1: the pre-check does no DML and no callout
  @isTest
  static void getSyncProblemsDoesNoDmlOrCallout() {
    Account acc = insertSaved('Parent_Entity', UserInfo.getUserId());
    Integer dmlBefore = Limits.getDmlStatements();
    Integer rowsBefore = Limits.getDmlRows();
    AccountSapSyncCheck.getSyncProblems(acc.Id);
    Assert.areEqual(
      dmlBefore,
      Limits.getDmlStatements(),
      'No DML statements expected'
    );
    Assert.areEqual(rowsBefore, Limits.getDmlRows(), 'No DML rows expected');
    Assert.areEqual(0, Limits.getCallouts(), 'No callouts expected');
  }

  // AC5
  @isTest
  static void salesUserCanRunTheCheck() {
    User sales = userByName(SALES_USERNAME);
    Account acc = insertSaved('Parent_Entity', sales.Id);
    List<String> problems;
    System.runAs(sales) {
      problems = AccountSapSyncCheck.getSyncProblems(acc.Id);
    }
    Assert.areEqual(
      0,
      problems.size(),
      'Sales user, complete account: ' + String.valueOf(problems)
    );
  }

  // AC5
  @isTest
  static void adminCanRunTheCheck() {
    Account acc = insertSaved('Parent_Entity', UserInfo.getUserId());
    User admin = [
      SELECT Id
      FROM User
      WHERE Profile.Name = 'System Administrator' AND IsActive = TRUE
      LIMIT 1
    ];
    List<String> problems;
    System.runAs(admin) {
      problems = AccountSapSyncCheck.getSyncProblems(acc.Id);
    }
    Assert.areEqual(0, problems.size(), String.valueOf(problems));
  }

  // AC5: no Account access -> friendly message, no exception
  @isTest
  static void userWithoutAccountAccessGetsNoAccessMessage() {
    Account acc = insertSaved('Parent_Entity', UserInfo.getUserId());
    User none = userByName(NO_ACCESS_USERNAME);
    List<String> problems;
    System.runAs(none) {
      problems = AccountSapSyncCheck.getSyncProblems(acc.Id);
    }
    Assert.areEqual(1, problems.size(), String.valueOf(problems));
    Assert.areEqual(AccountSapSyncCheck.NO_ACCESS_MESSAGE, problems[0]);
  }

  // AC5: deleted Id gives the same message
  @isTest
  static void deletedAccountGetsNoAccessMessage() {
    Account acc = insertSaved('Parent_Entity', UserInfo.getUserId());
    delete acc;
    List<String> problems = AccountSapSyncCheck.getSyncProblems(acc.Id);
    Assert.areEqual(
      new List<String>{ AccountSapSyncCheck.NO_ACCESS_MESSAGE },
      problems
    );
  }

  // ---- acc-46: Customer AQL document rule ----

  // AC3: new accounts default to PGP, which needs no AQL file
  @isTest
  static void newAccountDefaultsToPgpAndPasses() {
    Account acc = insertSaved('Parent_Entity', UserInfo.getUserId());
    Assert.areEqual(
      'PGP',
      [SELECT Customer_AQL__c FROM Account WHERE Id = :acc.Id].Customer_AQL__c,
      'Default Customer AQL'
    );
    Assert.areEqual(0, AccountSapSyncCheck.getSyncProblems(acc.Id).size());
  }

  // AC4: validation rule retired - an account can be saved as Customer without a document
  @isTest
  static void customerCanBeSavedWithoutDocument() {
    Account acc = insertSaved('Parent_Entity', UserInfo.getUserId());
    acc.Customer_AQL__c = 'Customer';
    update acc;
    Assert.areEqual(
      'Customer',
      [SELECT Customer_AQL__c FROM Account WHERE Id = :acc.Id].Customer_AQL__c
    );
  }

  // AC5: Customer + no document blocks the sync (Entity and Branch)
  @isTest
  static void customerWithoutAqlDocumentIsAProblem() {
    User sales = userByName(SALES_USERNAME);
    Account entity = insertCustomerAql('Parent_Entity', sales.Id);
    Account branch = insertCustomerAql('Branch', sales.Id);
    assertOnlyAqlProblem(syncAsSales(entity.Id), 'Entity');
    // A saved Branch also lacks Partner Function Grouping: count only the AQL line
    Integer aqlLines = 0;
    for (String p : syncAsSales(branch.Id)) {
      if (isAqlProblem(p)) {
        aqlLines++;
      }
    }
    Assert.areEqual(1, aqlLines, 'Branch needs the AQL document too');
  }

  // AC5: Customer + a Customer AQL file passes
  @isTest
  static void customerWithAqlDocumentHasNoProblem() {
    User sales = userByName(SALES_USERNAME);
    Account acc = insertCustomerAql('Parent_Entity', sales.Id);
    attachTypedFile(acc.Id, 'AQL.pdf', Blob.valueOf('aql'), 'Customer AQL');
    Assert.areEqual(0, syncAsSales(acc.Id).size(), 'AQL file present');
  }

  // AC5: a file of another type does not count
  @isTest
  static void customerWithOtherTypedDocumentIsAProblem() {
    User sales = userByName(SALES_USERNAME);
    Account acc = insertCustomerAql('Parent_Entity', sales.Id);
    attachTypedFile(acc.Id, 'W9.pdf', Blob.valueOf('w9'), 'W-9');
    assertOnlyAqlProblem(syncAsSales(acc.Id), 'Other type');
  }

  // AC5: an older version typed Customer AQL still counts when the latest version has another type.
  // (A new version without a type keeps the previous type in DEV, so the newer version is typed W-9 here.)
  @isTest
  static void olderAqlVersionWithNewerOtherTypedVersionCounts() {
    User sales = userByName(SALES_USERNAME);
    Account acc = insertCustomerAql('Parent_Entity', sales.Id);
    Id docId = attachTypedFile(
      acc.Id,
      'AQL.pdf',
      Blob.valueOf('v1'),
      'Customer AQL'
    );
    insert new ContentVersion(
      ContentDocumentId = docId,
      Title = 'AQL.pdf',
      PathOnClient = 'AQL.pdf',
      VersionData = Blob.valueOf('v2'),
      ContentVersion__c = 'W-9'
    );
    Assert.areEqual(
      'W-9',
      [
        SELECT ContentVersion__c
        FROM ContentVersion
        WHERE ContentDocumentId = :docId AND IsLatest = TRUE
      ]
      .ContentVersion__c,
      'Latest version has another type'
    );
    Assert.areEqual(0, syncAsSales(acc.Id).size(), 'Older typed version counts');
  }

  // AC5: an AQL file linked to a different account does not count
  @isTest
  static void aqlDocumentOnAnotherAccountDoesNotCount() {
    User sales = userByName(SALES_USERNAME);
    Account acc = insertCustomerAql('Parent_Entity', sales.Id);
    Account other = insertSaved('Parent_Entity', sales.Id);
    attachTypedFile(other.Id, 'AQL.pdf', Blob.valueOf('aql'), 'Customer AQL');
    assertOnlyAqlProblem(syncAsSales(acc.Id), 'Doc on another account');
  }

  // AC3/AC5: PGP and blank never need a file
  @isTest
  static void pgpAndBlankAqlNeedNoDocument() {
    for (String value : new List<String>{ 'PGP', null }) {
      Account acc = completeAccount('Entity');
      acc.Customer_AQL__c = value;
      Assert.areEqual(
        0,
        AccountSapSyncCheck.check(acc, 0, new List<String>(), false).size(),
        'Customer AQL ' + value
      );
    }
  }

  // AC5: the AQL problem is added to existing problems
  @isTest
  static void aqlProblemIsCombinedWithOtherProblems() {
    Account acc = completeAccount('Entity');
    acc.Name = null;
    acc.Customer_AQL__c = 'Customer';
    List<String> problems = AccountSapSyncCheck.check(
      acc,
      AccountSapSyncCheck.MAX_FILE_BYTES + 1,
      new List<String>(),
      false
    );
    Assert.areEqual(3, problems.size(), String.valueOf(problems));
    Assert.isTrue(isAqlProblem(problems[1]), String.valueOf(problems));
  }

  // AC5: 2/3-arg overloads skip the AQL rule; the 4-arg overload applies it
  @isTest
  static void shortOverloadsSkipTheAqlRule() {
    Account acc = completeAccount('Entity');
    acc.Customer_AQL__c = 'Customer';
    Assert.areEqual(0, AccountSapSyncCheck.check(acc, 0).size());
    Assert.areEqual(
      0,
      AccountSapSyncCheck.check(acc, 0, new List<String>()).size()
    );
    Assert.areEqual(
      0,
      AccountSapSyncCheck.check(acc, 0, new List<String>(), true).size()
    );
    Assert.areEqual(
      1,
      AccountSapSyncCheck.check(acc, 0, new List<String>(), false).size()
    );
    Assert.areEqual(
      1,
      AccountSapSyncCheck.check(acc, 0, new List<String>(), null).size(),
      'null counts as no file'
    );
  }

  // AC5: location text for Customer AQL
  @isTest
  static void customerAqlLocationIsAccountInformation() {
    for (String rt : new List<String>{ 'Entity', 'Branch' }) {
      Assert.areEqual(
        'Customer AQL (Account Information)',
        AccountSapSyncCheck.fieldLocation(
          Account.Customer_AQL__c,
          completeAccount(rt)
        )
      );
    }
  }

  // AC5: pure check over 251 accounts, no SOQL
  @isTest
  static void bulkCheckOf251AccountsUsesNoSoql() {
    List<Account> accounts = new List<Account>();
    for (Integer i = 0; i < 251; i++) {
      Account acc = completeAccount('Entity');
      acc.Customer_AQL__c = Math.mod(i, 2) == 0 ? 'Customer' : 'PGP';
      accounts.add(acc);
    }
    Integer soql0 = Limits.getQueries();
    Integer withProblem = 0;
    for (Account acc : accounts) {
      if (
        !AccountSapSyncCheck.check(acc, 0, new List<String>(), false).isEmpty()
      ) {
        withProblem++;
      }
      Assert.areEqual(
        0,
        AccountSapSyncCheck.check(acc, 0, new List<String>(), true).size()
      );
    }
    Assert.areEqual(126, withProblem, 'Customer accounts (even indexes) have the problem');
    Assert.areEqual(soql0, Limits.getQueries(), 'No SOQL');
  }
}