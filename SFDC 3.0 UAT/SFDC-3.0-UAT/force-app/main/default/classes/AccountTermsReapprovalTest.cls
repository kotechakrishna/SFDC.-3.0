/**
 * UFRS Account 58: an SAP-synced (AccountNumber filled) account whose Payment Terms or Incoterms
 * change on a Sales Area, or whose Payment Terms change on a Company Code Detail, goes back to
 * approval:
 *   Sales_Area_After_Save_Terms_Change_Approval / Company_Code_Detail_After_Save_Terms_Change_Approval
 *     set the parent Approval Status to Submitted For Approval + Approval Change Summary,
 *   Account_Approval then submits the account to Multi_Level_Account_Approval_Process as its owner
 *     (or raises the no-approver error when Approver 1 is blank).
 * Plus: validation rules Block_Terms_Change_During_Acct_Approval (Sales Area / Company Code Detail; they now
 * lock every field while the account is pending, System Administrator included, see AccountApprovalChildLockTest),
 * the Account hard lock Lock_During_Approval, and the regression that credit changes no longer start an Account
 * approval (UFRS Account 19).
 *
 * Pending fixtures: children cannot be inserted under an account that is already pending (hard lock), so the account
 * is inserted without a status, its Sales Area / Company Code Detail is created, and only then lockAccount(...) moves
 * it to the pending status as an admin (blank -> Secondary starts nothing; blank -> Submitted For Approval starts a
 * real approval request through Account_Approval, which is harmless for these accounts that carry Approver 1-3).
 *
 * Accounts carry no Line of Business, so the approver matrix lookup never overwrites Approver 1/2/3
 * (they are set directly). Sales users edit the SAP-synced terms through a test-only permission set
 * (the profile has those fields read-only).
 */
@IsTest
private class AccountTermsReapprovalTest {
  private static final String SALES = 'atr.sales@acc58test.invalid';
  private static final String ADMIN_USER = 'atr.admin@acc58test.invalid';
  private static final String INTEG = 'atr.integ@acc58test.invalid';
  private static final String APPR1 = 'atr.appr1@acc58test.invalid';
  private static final String APPR2 = 'atr.appr2@acc58test.invalid';
  private static final String APPR3 = 'atr.appr3@acc58test.invalid';
  private static final String SUBMITTED = 'Submitted For Approval';
  private static final String SECONDARY = 'Under Secondary Approval';
  private static final String APPROVED = 'Approved';
  private static final String BULK_PREFIX = 'ATR Bulk ';
  private static final Integer BULK_COUNT = 251;
  // acc-58 approval lock: same text on every child lock validation rule
  private static final String BLOCK_TEXT =
    'This account is under approval. Fields can\'t be changed until the approvers decide.';
  // acc-58 hard lock on the Account itself (Lock_During_Approval)
  private static final String ACCOUNT_LOCK_TEXT =
    'This account is under approval. Nothing on it can be changed until the approvers decide, or the request is recalled.';
  private static final String NO_APPROVER_TEXT = 'no approver is set';
  // the flow summaries use the Unicode arrow (U+2192)
  private static final String ARROW =
    ' ' +
    String.fromCharArray(new List<Integer>{ 8594 }) +
    ' ';

  private static Integer seq = 0;

  @TestSetup
  static void setup() {
    System.runAs(new User(Id = UserInfo.getUserId())) {
      Id adminProfileId = profileId('System Administrator');
      insert new List<User>{
        newUser(profileId('PGP Minimum Access Profile'), SALES, 'atrsal'),
        newUser(adminProfileId, ADMIN_USER, 'atradm'),
        newUser(
          profileId('Minimum Access - API Only Integrations'),
          INTEG,
          'atrint'
        ),
        newUser(adminProfileId, APPR1, 'atrap1'),
        newUser(adminProfileId, APPR2, 'atrap2'),
        newUser(adminProfileId, APPR3, 'atrap3')
      };
      // The profiles only read these SAP-synced fields; grant edit like a role-specific permission set would.
      PermissionSet ps = new PermissionSet(
        Name = 'ATR_Terms_Edit_Test',
        Label = 'ATR Terms Edit Test'
      );
      insert ps;
      insert new List<FieldPermissions>{
        fieldEdit(ps.Id, 'Sales_Area__c', 'Payment_Terms__c'),
        fieldEdit(ps.Id, 'Sales_Area__c', 'Inco_Terms__c'),
        // Incoterm_Location__c is a required field: always editable, FieldPermissions rejects it
        fieldEdit(ps.Id, 'Company_Code_Detail__c', 'Payment_Terms__c')
      };
      // The integration user gets no permission sets: its licence rejects Account edit grants, and Apex DML
      // under System.runAs does not enforce object/field permissions anyway (only the $Profile.Name check matters)
      // Account_Field_Access carries Apex access to the approval email controller, which is rendered as the submitter
      Id accessId = [
        SELECT Id
        FROM PermissionSet
        WHERE Name = 'Account_Field_Access'
        LIMIT 1
      ]
      .Id;
      Id salesId = userByName(SALES).Id;
      insert new List<PermissionSetAssignment>{
        new PermissionSetAssignment(AssigneeId = salesId, PermissionSetId = ps.Id),
        new PermissionSetAssignment(
          AssigneeId = salesId,
          PermissionSetId = accessId
        )
      };
    }
    // Accounts of the bulk test live here so their insert has its own governor limits
    List<Account> bulkAccounts = new List<Account>();
    for (Integer i = 0; i < BULK_COUNT; i++) {
      Account a = newAccount(BULK_PREFIX + i, APPROVED, true);
      a.AccountNumber = '59' + String.valueOf(1000 + i);
      a.Line_of_Credit_Requested__c = 25000;
      bulkAccounts.add(a);
    }
    insert bulkAccounts;
  }

  // ------------------------------------------------------------------ helpers

  private static Id profileId(String name) {
    return [SELECT Id FROM Profile WHERE Name = :name LIMIT 1].Id;
  }

  private static User newUser(Id profId, String username, String alias) {
    return new User(
      ProfileId = profId,
      Username = username,
      Email = username,
      LastName = 'TermsReapproval',
      Alias = alias,
      TimeZoneSidKey = 'GMT',
      LocaleSidKey = 'en_US',
      EmailEncodingKey = 'UTF-8',
      LanguageLocaleKey = 'en_US'
    );
  }

  private static FieldPermissions fieldEdit(
    Id psId,
    String obj,
    String field
  ) {
    return new FieldPermissions(
      ParentId = psId,
      SobjectType = obj,
      Field = obj + '.' + field,
      PermissionsRead = true,
      PermissionsEdit = true
    );
  }

  private static Map<String, User> usersByName = new Map<String, User>();

  /** Cached: the 251-account setup loop would otherwise run one query per approver per account. */
  private static User userByName(String username) {
    if (!usersByName.containsKey(username)) {
      usersByName.put(
        username,
        [SELECT Id FROM User WHERE Username = :username LIMIT 1]
      );
    }
    return usersByName.get(username);
  }

  private static Id rtId(String devName) {
    return Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName()
      .get(devName)
      .getRecordTypeId();
  }

  /** In-memory Branch owned by the sales user; Approver 1-3 set directly (no LOB, so no matrix lookup). */
  private static Account newAccount(
    String name,
    String approvalStatus,
    Boolean withApprovers
  ) {
    Account a = new Account(
      Name = name,
      Country__c = 'IN',
      RecordTypeId = rtId('Branch'),
      OwnerId = userByName(SALES).Id,
      Approval_Status__c = approvalStatus
    );
    if (withApprovers) {
      a.Approver_1__c = userByName(APPR1).Id;
      a.Approver_2__c = userByName(APPR2).Id;
      a.Approver_3__c = userByName(APPR3).Id;
    }
    return a;
  }

  /** Inserted account; sapCode null gives a not-yet-synced account. ISNEW skips the status rules. */
  private static Account insertAccount(
    String approvalStatus,
    String sapCode,
    Boolean withApprovers
  ) {
    seq++;
    Account a = newAccount('ATR Account ' + seq, approvalStatus, withApprovers);
    a.AccountNumber = sapCode == null
      ? null
      : sapCode + String.valueOf(1000 + seq);
    insert a;
    return a;
  }

  /** Inserted account with a Line of Credit Requested value (null = blank); sapCode null = not SAP-coded. */
  private static Account creditAccount(
    String approvalStatus,
    String sapCode,
    Boolean withApprovers,
    Decimal requested
  ) {
    seq++;
    Account a = newAccount('ATR Credit ' + seq, approvalStatus, withApprovers);
    a.AccountNumber = sapCode == null
      ? null
      : sapCode + String.valueOf(1000 + seq);
    a.Line_of_Credit_Requested__c = requested;
    insert a;
    return a;
  }

  private static Boolean isPending(String status) {
    return status == SUBMITTED || status == SECONDARY;
  }

  /** SAP-coded account; a pending status is not applied here (see lockAccount), the account starts blank instead. */
  private static Account activeAccount(String approvalStatus) {
    return insertAccount(isPending(approvalStatus) ? null : approvalStatus, '58', true);
  }

  /** Moves an account created by activeAccount to the pending status, after its children were inserted. */
  private static void lockAccount(Id accId, String approvalStatus) {
    System.runAs(userByName(ADMIN_USER)) {
      update new Account(Id = accId, Approval_Status__c = approvalStatus);
    }
  }

  private static Sales_Area__c newArea(
    Id accId,
    String division,
    String payment,
    String inco
  ) {
    return new Sales_Area__c(
      Account__c = accId,
      Sales_Org__c = '1100',
      Distribution_Channel__c = '01',
      Division__c = division,
      Payment_Terms__c = payment,
      Inco_Terms__c = inco,
      Incoterm_Location__c = 'Pune'
    );
  }

  private static Sales_Area__c insertArea(
    Id accId,
    String payment,
    String inco
  ) {
    Sales_Area__c sa = newArea(accId, '00', payment, inco);
    insert sa;
    return sa;
  }

  private static Company_Code_Detail__c insertCompanyCode(
    Id accId,
    String payment
  ) {
    Company_Code_Detail__c cc = new Company_Code_Detail__c(
      Account__c = accId,
      Company_Code__c = '1100',
      Payment_Terms__c = payment
    );
    insert cc;
    return cc;
  }

  private static Account reload(Id accId) {
    return [
      SELECT Id, Approval_Status__c, Approval_Change_Summary__c
      FROM Account
      WHERE Id = :accId
    ];
  }

  private static Sales_Area__c reloadArea(Id areaId) {
    return [
      SELECT Id, Payment_Terms__c, Inco_Terms__c, Incoterm_Location__c
      FROM Sales_Area__c
      WHERE Id = :areaId
    ];
  }

  private static List<ProcessInstance> instances(Id accId) {
    return [
      SELECT Id, Status, SubmittedById
      FROM ProcessInstance
      WHERE TargetObjectId = :accId
    ];
  }

  /** Runs the single action under test as the given user; returns the DML error message, or null when it saved. */
  private static String attempt(String username, List<SObject> changes) {
    User u = userByName(username);
    String err;
    Test.startTest();
    System.runAs(u) {
      try {
        update changes;
      } catch (DmlException e) {
        err = e.getMessage();
      }
    }
    Test.stopTest();
    return err;
  }

  private static String attempt(String username, SObject change) {
    return attempt(username, new List<SObject>{ change });
  }

  private static void assertSubmitted(Id accId, String expectedSummary) {
    Account r = reload(accId);
    Assert.areEqual(
      SUBMITTED,
      r.Approval_Status__c,
      'Terms change puts the account up for approval'
    );
    Assert.areEqual(
      expectedSummary,
      r.Approval_Change_Summary__c,
      'Change summary names the area / company code and the changed terms'
    );
    List<ProcessInstance> pis = instances(accId);
    Assert.areEqual(1, pis.size(), 'One approval request for the account');
    Assert.areEqual('Pending', pis[0].Status, 'Request is pending');
    Assert.areEqual(
      userByName(SALES).Id,
      pis[0].SubmittedById,
      'Submitted as the account owner'
    );
  }

  private static void assertNotSubmitted(Id accId, String expectedStatus) {
    Account r = reload(accId);
    Assert.areEqual(
      expectedStatus,
      r.Approval_Status__c,
      'Approval status must not change'
    );
    Assert.isNull(r.Approval_Change_Summary__c, 'No change summary is written');
    Assert.areEqual(0, instances(accId).size(), 'No approval request started');
  }

  // ------------------------------------------------------------------ positive

  @IsTest
  static void salesAreaPaymentTermsChangeSubmitsAccountForApproval() {
    Account acc = activeAccount(APPROVED);
    Sales_Area__c sa = insertArea(acc.Id, '0001', 'CIF');

    String err = attempt(
      SALES,
      new Sales_Area__c(Id = sa.Id, Payment_Terms__c = '0002')
    );

    Assert.isNull(err, 'Sales user may change the terms: ' + err);
    assertSubmitted(
      acc.Id,
      'Sales Area 1100/01/00: Payment Terms 0001' + ARROW + '0002'
    );
    Assert.areEqual(
      '0002',
      reloadArea(sa.Id).Payment_Terms__c,
      'The new Payment Terms are saved'
    );
  }

  @IsTest
  static void salesAreaIncotermsOnlyChangeSubmitsAccountForApproval() {
    Account acc = activeAccount(APPROVED);
    Sales_Area__c sa = insertArea(acc.Id, '0001', 'CIF');

    String err = attempt(
      SALES,
      new Sales_Area__c(Id = sa.Id, Inco_Terms__c = 'CFR')
    );

    Assert.isNull(err, 'Incoterms change saved: ' + err);
    assertSubmitted(
      acc.Id,
      'Sales Area 1100/01/00: Incoterms CIF' + ARROW + 'CFR'
    );
  }

  @IsTest
  static void paymentTermsAndIncotermsInOneUpdateAreJoinedInTheSummary() {
    Account acc = activeAccount(APPROVED);
    Sales_Area__c sa = insertArea(acc.Id, '0001', 'CIF');

    String err = attempt(
      SALES,
      new Sales_Area__c(
        Id = sa.Id,
        Payment_Terms__c = '0002',
        Inco_Terms__c = 'CFR'
      )
    );

    Assert.isNull(err, 'Both terms saved: ' + err);
    assertSubmitted(
      acc.Id,
      'Sales Area 1100/01/00: Payment Terms 0001' +
        ARROW +
        '0002; Incoterms CIF' +
        ARROW +
        'CFR'
    );
  }

  @IsTest
  static void companyCodePaymentTermsChangeSubmitsAccountForApproval() {
    Account acc = activeAccount(APPROVED);
    Company_Code_Detail__c cc = insertCompanyCode(acc.Id, '0001');

    String err = attempt(
      SALES,
      new Company_Code_Detail__c(Id = cc.Id, Payment_Terms__c = '0002')
    );

    Assert.isNull(err, 'Company Code terms saved: ' + err);
    assertSubmitted(
      acc.Id,
      'Company Code 1100: Payment Terms 0001' + ARROW + '0002'
    );
  }

  // ------------------------------------------------------------------ negatives

  @IsTest
  static void fillingBlankTermsIsNotAChange() {
    Account acc = activeAccount(APPROVED);
    Sales_Area__c sa = insertArea(acc.Id, null, null);

    String err = attempt(
      SALES,
      new Sales_Area__c(
        Id = sa.Id,
        Payment_Terms__c = '0002',
        Inco_Terms__c = 'CIF'
      )
    );

    Assert.isNull(err, 'First fill saved: ' + err);
    Assert.areEqual(
      '0002',
      reloadArea(sa.Id).Payment_Terms__c,
      'Value filled'
    );
    assertNotSubmitted(acc.Id, APPROVED);
  }

  @IsTest
  static void accountWithoutSapCodeIsNotSubmitted() {
    Account acc = insertAccount(APPROVED, null, true);
    Sales_Area__c sa = insertArea(acc.Id, '0001', 'CIF');

    String err = attempt(
      SALES,
      new Sales_Area__c(Id = sa.Id, Payment_Terms__c = '0002')
    );

    Assert.isNull(err, 'Change saved: ' + err);
    Assert.areEqual(
      '0002',
      reloadArea(sa.Id).Payment_Terms__c,
      'Terms changed'
    );
    assertNotSubmitted(acc.Id, APPROVED);
  }

  @IsTest
  static void changeWhileApprovalAlreadyInProgressIsBlockedAndDoesNotResubmit() {
    // Under Secondary Approval is pending too (Approval_Pending__c): the lock rule stops the edit,
    // so no second approval starts either.
    Account acc = activeAccount(SECONDARY);
    Sales_Area__c sa = insertArea(acc.Id, '0001', 'CIF');
    lockAccount(acc.Id, SECONDARY);

    String err = attempt(
      SALES,
      new Sales_Area__c(Id = sa.Id, Payment_Terms__c = '0002')
    );

    Assert.isNotNull(err, 'Edit must be blocked under Secondary Approval');
    Assert.isTrue(err.contains(BLOCK_TEXT), 'Lock rule message: ' + err);
    Assert.areEqual(
      '0001',
      reloadArea(sa.Id).Payment_Terms__c,
      'Value unchanged after the block'
    );
    assertNotSubmitted(acc.Id, SECONDARY);
  }

  @IsTest
  static void skipAccountFlowsSettingSuppressesTheResubmission() {
    Account acc = activeAccount(APPROVED);
    Sales_Area__c sa = insertArea(acc.Id, '0001', 'CIF');
    insert new Flow_On_Off_Settings__c(
      SetupOwnerId = userByName(SALES).Id,
      Skip_Account_Flows__c = true
    );

    String err = attempt(
      SALES,
      new Sales_Area__c(Id = sa.Id, Payment_Terms__c = '0002')
    );

    Assert.isNull(err, 'Change saved: ' + err);
    Assert.areEqual(
      '0002',
      reloadArea(sa.Id).Payment_Terms__c,
      'Terms changed'
    );
    assertNotSubmitted(acc.Id, APPROVED);
  }

  @IsTest
  static void unrelatedSalesAreaFieldChangeDoesNotSubmit() {
    Account acc = activeAccount(APPROVED);
    Sales_Area__c sa = insertArea(acc.Id, '0001', 'CIF');

    String err = attempt(
      SALES,
      new Sales_Area__c(Id = sa.Id, Incoterm_Location__c = 'Delhi')
    );

    Assert.isNull(err, 'Change saved: ' + err);
    Sales_Area__c r = reloadArea(sa.Id);
    Assert.areEqual('Delhi', r.Incoterm_Location__c, 'Location changed');
    Assert.areEqual('0001', r.Payment_Terms__c, 'Payment Terms untouched');
    assertNotSubmitted(acc.Id, APPROVED);
  }

  @IsTest
  static void integrationProfileChangeDoesNotSubmit() {
    Account acc = activeAccount(APPROVED);
    Sales_Area__c sa = insertArea(acc.Id, '0001', 'CIF');

    String err = attempt(
      INTEG,
      new Sales_Area__c(Id = sa.Id, Payment_Terms__c = '0002')
    );

    Assert.isNull(err, 'SAP sync may change the terms: ' + err);
    Assert.areEqual(
      '0002',
      reloadArea(sa.Id).Payment_Terms__c,
      'Terms changed'
    );
    assertNotSubmitted(acc.Id, APPROVED);
  }

  // ------------------------------------------------------------------ lock rule while the approval is pending

  @IsTest
  static void salesAreaPaymentTermsBlockedWhileSubmitted() {
    Account acc = activeAccount(SUBMITTED);
    Sales_Area__c sa = insertArea(acc.Id, '0001', 'CIF');
    lockAccount(acc.Id, SUBMITTED);

    String err = attempt(
      SALES,
      new Sales_Area__c(Id = sa.Id, Payment_Terms__c = '0002')
    );

    Assert.isNotNull(err, 'Edit must be blocked');
    Assert.isTrue(err.contains(BLOCK_TEXT), 'Validation rule message: ' + err);
    Assert.areEqual(
      '0001',
      reloadArea(sa.Id).Payment_Terms__c,
      'Value unchanged after the block'
    );
  }

  @IsTest
  static void salesAreaIncotermsBlockedWhileSubmitted() {
    Account acc = activeAccount(SUBMITTED);
    Sales_Area__c sa = insertArea(acc.Id, '0001', 'CIF');
    lockAccount(acc.Id, SUBMITTED);

    String err = attempt(
      SALES,
      new Sales_Area__c(Id = sa.Id, Inco_Terms__c = 'CFR')
    );

    Assert.isNotNull(err, 'Edit must be blocked');
    Assert.isTrue(err.contains(BLOCK_TEXT), 'Validation rule message: ' + err);
    Assert.areEqual(
      'CIF',
      reloadArea(sa.Id).Inco_Terms__c,
      'Value unchanged after the block'
    );
  }

  @IsTest
  static void companyCodePaymentTermsBlockedWhileSubmitted() {
    Account acc = activeAccount(SUBMITTED);
    Company_Code_Detail__c cc = insertCompanyCode(acc.Id, '0001');
    lockAccount(acc.Id, SUBMITTED);

    String err = attempt(
      SALES,
      new Company_Code_Detail__c(Id = cc.Id, Payment_Terms__c = '0002')
    );

    Assert.isNotNull(err, 'Edit must be blocked');
    Assert.isTrue(err.contains(BLOCK_TEXT), 'Validation rule message: ' + err);
    Assert.areEqual(
      '0001',
      [SELECT Payment_Terms__c FROM Company_Code_Detail__c WHERE Id = :cc.Id]
      .Payment_Terms__c,
      'Value unchanged after the block'
    );
  }

  @IsTest
  static void adminIsBlockedFromTermsChangeWhileSubmitted() {
    Account acc = activeAccount(SUBMITTED);
    Sales_Area__c sa = insertArea(acc.Id, '0001', 'CIF');
    lockAccount(acc.Id, SUBMITTED);

    String err = attempt(
      ADMIN_USER,
      new Sales_Area__c(Id = sa.Id, Payment_Terms__c = '0002')
    );

    Assert.isNotNull(err, 'System Administrator is no longer exempt');
    Assert.isTrue(err.contains(BLOCK_TEXT), 'Lock rule message: ' + err);
    Assert.areEqual(
      '0001',
      reloadArea(sa.Id).Payment_Terms__c,
      'Terms unchanged after the block'
    );
    Assert.areEqual(
      SUBMITTED,
      reload(acc.Id).Approval_Status__c,
      'Approval status unchanged'
    );
  }

  // ------------------------------------------------------------------ no approver

  @IsTest
  static void termsChangeWithoutApproverIsRejectedAndRolledBack() {
    Account acc = insertAccount(APPROVED, '58', false);
    Sales_Area__c sa = insertArea(acc.Id, '0001', 'CIF');

    String err = attempt(
      SALES,
      new Sales_Area__c(Id = sa.Id, Payment_Terms__c = '0002')
    );

    Assert.isNotNull(err, 'No approver: the save must fail');
    Assert.isTrue(err.contains(NO_APPROVER_TEXT), 'No-approver error: ' + err);
    Assert.areEqual(
      '0001',
      reloadArea(sa.Id).Payment_Terms__c,
      'Sales Area value unchanged'
    );
    assertNotSubmitted(acc.Id, APPROVED);
  }

  // ------------------------------------------------------------------ credit regression (UFRS Account 19)

  @IsTest
  static void creditLimitChangeDoesNotStartAnApproval() {
    Account acc = activeAccount(APPROVED);

    String err = attempt(
      ADMIN_USER,
      new Account(Id = acc.Id, Credit_Limit__c = 50000)
    );

    Assert.isNull(err, 'Credit limit saved: ' + err);
    assertNotSubmitted(acc.Id, APPROVED);
  }

  @IsTest
  static void creditLineFieldChangesDoNotStartAnApproval() {
    Account acc = activeAccount(APPROVED);

    String err = attempt(
      ADMIN_USER,
      new Account(
        Id = acc.Id,
        Credit_Line_Actual__c = 1000,
        Credit_Line_Consumed__c = 400,
        Credit_Line_Available__c = 600
      )
    );

    Assert.isNull(err, 'Credit lines saved: ' + err);
    assertNotSubmitted(acc.Id, APPROVED);
  }

  // ------------------------------------------------------------------ bulk

  @IsTest
  static void bulk251SalesAreasOnDifferentAccountsAllSubmit() {
    String namePattern = BULK_PREFIX + '%';
    List<Account> accounts = [
      SELECT Id
      FROM Account
      WHERE Name LIKE :namePattern
    ];
    Assert.areEqual(BULK_COUNT, accounts.size(), 'Precondition: bulk accounts');
    List<Sales_Area__c> areas = new List<Sales_Area__c>();
    for (Account a : accounts) {
      areas.add(newArea(a.Id, '00', '0001', 'CIF'));
    }
    insert areas;
    List<Sales_Area__c> changes = new List<Sales_Area__c>();
    for (Sales_Area__c sa : areas) {
      changes.add(new Sales_Area__c(Id = sa.Id, Payment_Terms__c = '0002'));
    }

    String err = attempt(SALES, changes); // one DML across the 200-record chunk boundary

    Assert.isNull(err, 'Bulk update within governor limits: ' + err);
    Set<Id> accountIds = new Map<Id, Account>(accounts).keySet();
    Assert.areEqual(
      BULK_COUNT,
      [
        SELECT COUNT()
        FROM Account
        WHERE Id IN :accountIds AND Approval_Status__c = :SUBMITTED
      ],
      'Every account submitted'
    );
    Assert.areEqual(
      BULK_COUNT,
      [
        SELECT COUNT()
        FROM ProcessInstance
        WHERE TargetObjectId IN :accountIds AND Status = 'Pending'
      ],
      'One pending approval request per account'
    );
  }

  @IsTest
  static void twoSalesAreasOfTheSameAccountInOneDmlSubmitTheAccountOnce() {
    // KNOWN RISK: both Sales Area interviews update the same parent Account in one bulk run. If this fails
    // with "Duplicate id in list", that is the real Flow limitation to escalate (do not wrap it in try/catch):
    // Sales_Area_After_Save_Terms_Change_Approval would need a different bulk design.
    Account accA = activeAccount(APPROVED);
    Account accB = activeAccount(APPROVED);
    List<Sales_Area__c> areas = new List<Sales_Area__c>{
      newArea(accA.Id, '00', '0001', 'CIF'),
      newArea(accA.Id, 'CP', '0001', 'CIF'),
      newArea(accB.Id, '00', '0001', 'CIF')
    };
    insert areas;
    List<Sales_Area__c> changes = new List<Sales_Area__c>();
    for (Sales_Area__c sa : areas) {
      changes.add(new Sales_Area__c(Id = sa.Id, Payment_Terms__c = '0002'));
    }

    String err = attempt(SALES, changes);

    Assert.isNull(err, 'Same-account bulk update must succeed: ' + err);
    for (Account a : new List<Account>{ accA, accB }) {
      Account r = reload(a.Id);
      Assert.areEqual(SUBMITTED, r.Approval_Status__c, 'Account submitted');
      Assert.isTrue(
        r.Approval_Change_Summary__c.startsWith('Sales Area 1100/01/') &&
        r.Approval_Change_Summary__c.contains(
          'Payment Terms 0001' + ARROW + '0002'
        ),
        'Summary written: ' + r.Approval_Change_Summary__c
      );
      Assert.areEqual(
        1,
        instances(a.Id).size(),
        'Exactly one approval request per account'
      );
    }
  }

  // ------------------------------------------------------------------ requested credit change (Before_Account_Save)

  private static Account reloadCredit(Id accId) {
    return [
      SELECT
        Id,
        Approval_Status__c,
        Approval_Change_Summary__c,
        Accout_Status__c,
        Line_of_Credit_Requested__c
      FROM Account
      WHERE Id = :accId
    ];
  }

  private static void assertCreditValue(Id accId, Decimal expected) {
    Assert.areEqual(
      expected,
      reloadCredit(accId).Line_of_Credit_Requested__c,
      'Line of Credit Requested value'
    );
  }

  @IsTest
  static void requestedCreditChangeSubmitsAccountForApproval() {
    Account acc = creditAccount(APPROVED, '58', true, 25000);

    String err = attempt(
      SALES,
      new Account(Id = acc.Id, Line_of_Credit_Requested__c = 50000)
    );

    Assert.isNull(err, 'Requested credit saved: ' + err);
    assertSubmitted(acc.Id, 'Requested credit limit 25000' + ARROW + '50000');
    Account r = reloadCredit(acc.Id);
    Assert.areEqual(
      'Active',
      r.Accout_Status__c,
      'SAP-coded account stays Active while under approval'
    );
    Assert.areEqual(50000, r.Line_of_Credit_Requested__c, 'New value saved');
  }

  @IsTest
  static void requestedCreditFilledFromBlankSubmitsAccountForApproval() {
    Account acc = creditAccount(APPROVED, '58', true, null);

    String err = attempt(
      SALES,
      new Account(Id = acc.Id, Line_of_Credit_Requested__c = 50000)
    );

    Assert.isNull(err, 'First fill saved: ' + err);
    assertCreditValue(acc.Id, 50000);
    assertSubmitted(acc.Id, 'Requested credit limit (blank)' + ARROW + '50000');
  }

  @IsTest
  static void requestedCreditChangeWithoutSapCodeIsNotSubmitted() {
    Account acc = creditAccount(APPROVED, null, true, 25000);

    String err = attempt(
      SALES,
      new Account(Id = acc.Id, Line_of_Credit_Requested__c = 50000)
    );

    Assert.isNull(err, 'Change saved: ' + err);
    assertCreditValue(acc.Id, 50000);
    assertNotSubmitted(acc.Id, APPROVED);
  }

  @IsTest
  static void requestedCreditChangeWhileApprovalInProgressIsBlocked() {
    // inserted already pending: no children are involved, and inserts are not locked
    Account acc = creditAccount(SECONDARY, '58', true, 25000);

    String err = attempt(
      SALES,
      new Account(Id = acc.Id, Line_of_Credit_Requested__c = 50000)
    );

    Assert.isNotNull(err, 'Account hard lock: the save must fail');
    Assert.isTrue(err.contains(ACCOUNT_LOCK_TEXT), 'Account lock message: ' + err);
    assertCreditValue(acc.Id, 25000);
    assertNotSubmitted(acc.Id, SECONDARY);
  }

  @IsTest
  static void requestedCreditChangeWithStatusChangedInTheSameSaveKeepsThatStatus() {
    Account acc = creditAccount(APPROVED, '58', true, 25000);

    String err = attempt(
      ADMIN_USER,
      new Account(
        Id = acc.Id,
        Line_of_Credit_Requested__c = 50000,
        Approval_Status__c = 'Rejected'
      )
    );

    Assert.isNull(err, 'Admin may set the status directly: ' + err);
    assertCreditValue(acc.Id, 50000);
    assertNotSubmitted(acc.Id, 'Rejected');
  }

  @IsTest
  static void skipAccountFlowsSettingSuppressesTheRequestedCreditApproval() {
    Account acc = creditAccount(APPROVED, '58', true, 25000);
    insert new Flow_On_Off_Settings__c(
      SetupOwnerId = userByName(SALES).Id,
      Skip_Account_Flows__c = true
    );

    String err = attempt(
      SALES,
      new Account(Id = acc.Id, Line_of_Credit_Requested__c = 50000)
    );

    Assert.isNull(err, 'Change saved: ' + err);
    assertCreditValue(acc.Id, 50000);
    assertNotSubmitted(acc.Id, APPROVED);
  }

  // No integration-profile test for requested credit: a test-created "Minimum Access - API Only Integrations"
  // user has no Account access and its licence rejects an Account grant, so the save is denied before the flow.
  // The same $Profile.Name exclusion is covered by integrationProfileChangeDoesNotSubmit (Sales Area), and SAP
  // has no FieldsMapping__c row for Line_of_Credit_Requested__c, so it never writes this field.

  @IsTest
  static void otherCreditFieldChangeAloneDoesNotSubmit() {
    Account acc = creditAccount(APPROVED, '58', true, 25000);

    String err = attempt(
      SALES,
      new Account(Id = acc.Id, Credit_Limit__c = 70000)
    );

    Assert.isNull(err, 'Credit limit saved: ' + err);
    assertCreditValue(acc.Id, 25000);
    assertNotSubmitted(acc.Id, APPROVED);
  }

  @IsTest
  static void requestedCreditChangeWithoutApproverIsRejectedAndRolledBack() {
    Account acc = creditAccount(APPROVED, '58', false, 25000);

    String err = attempt(
      SALES,
      new Account(Id = acc.Id, Line_of_Credit_Requested__c = 50000)
    );

    Assert.isNotNull(err, 'No approver: the save must fail');
    Assert.isTrue(err.contains(NO_APPROVER_TEXT), 'No-approver error: ' + err);
    assertCreditValue(acc.Id, 25000);
    assertNotSubmitted(acc.Id, APPROVED);
  }

  @IsTest
  static void bulk200RequestedCreditChangesAllSubmit() {
    String namePattern = BULK_PREFIX + '%';
    List<Account> accounts = [
      SELECT Id
      FROM Account
      WHERE Name LIKE :namePattern
      ORDER BY AccountNumber
      LIMIT 200
    ];
    Assert.areEqual(200, accounts.size(), 'Precondition: bulk accounts');
    List<Account> changes = new List<Account>();
    for (Account a : accounts) {
      changes.add(new Account(Id = a.Id, Line_of_Credit_Requested__c = 50000));
    }

    String err = attempt(SALES, changes); // one chunk of 200

    Assert.isNull(err, 'Bulk update within governor limits: ' + err);
    Set<Id> accountIds = new Map<Id, Account>(accounts).keySet();
    String expectedSummary = 'Requested credit limit 25000' + ARROW + '50000';
    Integer submittedCount = 0;
    // long text area cannot be filtered in SOQL: count in Apex
    for (Account r : [
      SELECT Approval_Status__c, Approval_Change_Summary__c
      FROM Account
      WHERE Id IN :accountIds
    ]) {
      if (
        r.Approval_Status__c == SUBMITTED &&
        r.Approval_Change_Summary__c == expectedSummary
      ) {
        submittedCount++;
      }
    }
    Assert.areEqual(200, submittedCount, 'Every account submitted with the summary');
    Assert.areEqual(
      200,
      [
        SELECT COUNT()
        FROM ProcessInstance
        WHERE TargetObjectId IN :accountIds AND Status = 'Pending'
      ],
      'One pending approval request per account'
    );
  }
}