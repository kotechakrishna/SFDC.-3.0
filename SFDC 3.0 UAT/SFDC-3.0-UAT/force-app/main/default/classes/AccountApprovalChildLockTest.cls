/**
 * UFRS Account 58 hard approval lock: while the parent Account is Submitted For Approval, Under Secondary Approval
 * or Under Final Approval (Account.Approval_Pending__c), NOBODY except 'Minimum Access - API Only Integrations'
 * (and system automation without a profile) can edit, insert or delete its Sales Areas, Company Code Details,
 * Credit Management Details, Partner Functions and Output Taxes, nor edit or insert its Contacts. System
 * Administrators are no longer exempt. Edit/insert are stopped by the Lock_During_Account_Approval validation rules
 * (Block_Terms_Change_During_Acct_Approval on Sales Area / Company Code Detail), delete by the
 * *_Before_Delete_Approval_Lock flows. Contact delete is not part of the lock (the profile cannot delete Contacts).
 *
 * Fixture pattern: children cannot be inserted under an account that is already pending (not even by an admin), so
 * the account is inserted with a blank status, an admin creates all children, and only then an admin update moves the
 * account to the pending status (blank -> Submitted For Approval starts a real approval request via Account_Approval,
 * which is fine for these SAP-coded accounts with Approver 1-3 set directly; blank -> Secondary/Final passes both
 * Account validation rules and starts nothing). Approved / Rejected / blank accounts are inserted in that status.
 */
@IsTest
private class AccountApprovalChildLockTest {
  private static final String SALES = 'acl.sales@acc58lock.invalid';
  private static final String ADMIN_USER = 'acl.admin@acc58lock.invalid';
  private static final String INTEG = 'acl.integ@acc58lock.invalid';
  private static final String APPR1 = 'acl.appr1@acc58lock.invalid';
  private static final String APPR2 = 'acl.appr2@acc58lock.invalid';
  private static final String APPR3 = 'acl.appr3@acc58lock.invalid';
  private static final String SUBMITTED = 'Submitted For Approval';
  private static final String SECONDARY = 'Under Secondary Approval';
  private static final String FINAL_STEP = 'Under Final Approval';
  private static final String APPROVED = 'Approved';
  private static final String REJECTED = 'Rejected';
  private static final String LOCK_TEXT =
    'This account is under approval. Fields can\'t be changed until the approvers decide.';
  private static final Integer BULK_COUNT = 251;

  private static Integer seq = 0;

  @TestSetup
  static void setup() {
    System.runAs(new User(Id = UserInfo.getUserId())) {
      Id adminProfileId = profileId('System Administrator');
      insert new List<User>{
        newUser(profileId('PGP Minimum Access Profile'), SALES, 'aclsal'),
        newUser(adminProfileId, ADMIN_USER, 'acladm'),
        newUser(
          profileId('Minimum Access - API Only Integrations'),
          INTEG,
          'aclint'
        ),
        newUser(adminProfileId, APPR1, 'aclap1'),
        newUser(adminProfileId, APPR2, 'aclap2'),
        newUser(adminProfileId, APPR3, 'aclap3')
      };
      // Apex DML under runAs does not enforce object/field permissions: the sales user only needs the
      // permission sets for the Account approval email (Apex access) and the Approval Pending read access.
      // The integration user gets none: its licence rejects Account grants (see AccountTermsReapprovalTest).
      Id salesId = userByName(SALES).Id;
      // Test DML under runAs enforces the user's field-level security: grant edit on every non-required field
      // the tests write (the profile has them read-only; required fields cannot carry field permissions)
      PermissionSet editPs = new PermissionSet(
        Name = 'ACL_Edit_Test',
        Label = 'ACL Edit Test'
      );
      insert editPs;
      insert new List<FieldPermissions>{
        fieldEdit(editPs.Id, 'Sales_Area__c', 'Account__c'),
        fieldEdit(editPs.Id, 'Sales_Area__c', 'Sales_Org__c'),
        fieldEdit(editPs.Id, 'Sales_Area__c', 'Distribution_Channel__c'),
        fieldEdit(editPs.Id, 'Sales_Area__c', 'Division__c'),
        fieldEdit(editPs.Id, 'Sales_Area__c', 'Payment_Terms__c'),
        fieldEdit(editPs.Id, 'Sales_Area__c', 'Inco_Terms__c'),
        fieldEdit(editPs.Id, 'Company_Code_Detail__c', 'Account__c'),
        fieldEdit(editPs.Id, 'Company_Code_Detail__c', 'Payment_Terms__c'),
        fieldEdit(editPs.Id, 'Company_Code_Detail__c', 'Sort_Key__c'),
        fieldEdit(editPs.Id, 'Credit_Management_Detail__c', 'Account__c'),
        fieldEdit(editPs.Id, 'Credit_Management_Detail__c', 'Limit_Defined__c'),
        fieldEdit(editPs.Id, 'Credit_Management_Detail__c', 'Score__c'),
        fieldEdit(editPs.Id, 'Partner_Function__c', 'Sales_Area__c')
      };
      // Standard Contact fields: saved separately so a field that cannot carry permissions does not break the setup
      Database.insert(
        new List<FieldPermissions>{
          fieldEdit(editPs.Id, 'Contact', 'Description'),
          fieldEdit(editPs.Id, 'Contact', 'AccountId')
        },
        false
      );
      List<PermissionSetAssignment> assignments = new List<PermissionSetAssignment>{
        new PermissionSetAssignment(AssigneeId = salesId, PermissionSetId = editPs.Id)
      };
      for (PermissionSet ps : [
        SELECT Id
        FROM PermissionSet
        WHERE
          Name IN (
            'Account_Field_Access',
            'Sales_Area_Field_Access',
            'Company_Code_Detail_Field_Access',
            'Credit_Management_Detail_Field_Access',
            'Partner_Function_Field_Access',
            'Output_Tax_Field_Access',
            'Contact_Field_Access'
          )
      ]) {
        assignments.add(
          new PermissionSetAssignment(
            AssigneeId = salesId,
            PermissionSetId = ps.Id
          )
        );
      }
      insert assignments;
    }
    // Credit Management Detail inserts/updates start their own approval flow: switch it off for everybody
    insert new Flow_On_Off_Settings__c(
      SetupOwnerId = UserInfo.getOrganizationId(),
      Skip_Credit_Management_Flows__c = true
    );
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
      LastName = 'ChildLock',
      Alias = alias,
      TimeZoneSidKey = 'GMT',
      LocaleSidKey = 'en_US',
      EmailEncodingKey = 'UTF-8',
      LanguageLocaleKey = 'en_US'
    );
  }

  private static FieldPermissions fieldEdit(Id psId, String obj, String field) {
    return new FieldPermissions(
      ParentId = psId,
      SobjectType = obj,
      Field = obj + '.' + field,
      PermissionsRead = true,
      PermissionsEdit = true
    );
  }

  private static Map<String, User> usersByName = new Map<String, User>();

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

  // Active picklist values other than the BP/SP/SH/PY defaults the Sales Area flow creates
  private static String extraPartnerFunction() {
    for (
      Schema.PicklistEntry e : Partner_Function__c.Partner_Function__c.getDescribe()
        .getPicklistValues()
    ) {
      if (
        e.isActive() &&
        !new Set<String>{ 'BP', 'SP', 'SH', 'PY' }.contains(e.getValue())
      ) {
        return e.getValue();
      }
    }
    return null;
  }

  private static Boolean isPending(String status) {
    return status == SUBMITTED || status == SECONDARY || status == FINAL_STEP;
  }

  /**
   * SAP-coded Branch owned by the sales user. A pending status is NOT applied here (children could not be added
   * afterwards): call lockAccount once the children exist.
   */
  private static Account insertAccount(String approvalStatus) {
    seq++;
    Account a = new Account(
      Name = 'ACL Account ' + seq,
      Country__c = 'IN',
      RecordTypeId = rtId('Branch'),
      OwnerId = userByName(SALES).Id,
      Approval_Status__c = isPending(approvalStatus) ? null : approvalStatus,
      AccountNumber = '58' + String.valueOf(1000 + seq),
      Approver_1__c = userByName(APPR1).Id,
      Approver_2__c = userByName(APPR2).Id,
      Approver_3__c = userByName(APPR3).Id
    );
    insert a;
    return a;
  }

  /** Moves the account to the pending status as an admin (no-op for a non-pending status). */
  private static void lockAccount(Id accId, String approvalStatus) {
    if (!isPending(approvalStatus)) {
      return;
    }
    System.runAs(userByName(ADMIN_USER)) {
      update new Account(Id = accId, Approval_Status__c = approvalStatus);
    }
  }

  private class Fixture {
    Id accId;
    Id saId;
    Id ccdId;
    Id cmdId;
    Id pfId;
    Id otId;
    Id contactId;
  }

  /** Account in the given status with one child of every locked object (children created before the account is locked). */
  private static Fixture build(String approvalStatus) {
    Account acc = insertAccount(approvalStatus);
    Fixture f = new Fixture();
    f.accId = acc.Id;
    System.runAs(userByName(ADMIN_USER)) {
      Sales_Area__c sa = new Sales_Area__c(
        Account__c = acc.Id,
        Sales_Org__c = '1100',
        Distribution_Channel__c = '01',
        Division__c = '00',
        Payment_Terms__c = '0001',
        Inco_Terms__c = 'CIF',
        Incoterm_Location__c = 'Pune'
      );
      insert sa;
      f.saId = sa.Id;
      Company_Code_Detail__c ccd = new Company_Code_Detail__c(
        Account__c = acc.Id,
        Company_Code__c = '1100',
        Payment_Terms__c = '0001'
      );
      insert ccd;
      f.ccdId = ccd.Id;
      Credit_Management_Detail__c cmd = new Credit_Management_Detail__c(
        Account__c = acc.Id,
        Credit_Segment__c = '0000',
        Limit_Defined__c = 1000
      );
      insert cmd;
      f.cmdId = cmd.Id;
      Output_Tax__c ot = new Output_Tax__c(
        Account__c = acc.Id,
        Sales_Area__c = sa.Id,
        Tax_Condition_Type_Code__c = 'JOCG'
      );
      insert ot;
      f.otId = ot.Id;
      Contact c = new Contact(
        LastName = 'ACL Contact',
        AccountId = acc.Id,
        OwnerId = userByName(SALES).Id
      );
      insert c;
      f.contactId = c.Id;
      // BP/SP/SH/PY are created by the Sales Area After Save flow
      f.pfId = [
        SELECT Id
        FROM Partner_Function__c
        WHERE Sales_Area__c = :sa.Id
        LIMIT 1
      ]
      .Id;
    }
    lockAccount(acc.Id, approvalStatus);
    return f;
  }

  /** One edit per locked object, on fields the terms-change flows ignore (no re-approval is triggered). */
  private static List<SObject> edits(Fixture f) {
    return new List<SObject>{
      new Sales_Area__c(Id = f.saId, Incoterm_Location__c = 'Delhi'),
      new Company_Code_Detail__c(Id = f.ccdId, Sort_Key__c = '001'),
      new Credit_Management_Detail__c(Id = f.cmdId, Score__c = '99'),
      // same-value save: runs the lock rule without touching the system-only SAP sync flag or the partner key
      new Partner_Function__c(Id = f.pfId, Business_Partner__c = f.accId),
      new Output_Tax__c(Id = f.otId, Tax_Description__c = 'Edited'),
      new Contact(Id = f.contactId, Description = 'Edited')
    };
  }

  /** One new child per locked object (values differ from the fixture rows to avoid duplicate rules). */
  private static List<SObject> inserts(Fixture f) {
    return new List<SObject>{
      new Sales_Area__c(
        Account__c = f.accId,
        Sales_Org__c = '1100',
        Distribution_Channel__c = '01',
        Division__c = 'CP',
        Payment_Terms__c = '0001',
        Inco_Terms__c = 'CIF',
        Incoterm_Location__c = 'Pune'
      ),
      new Company_Code_Detail__c(
        Account__c = f.accId,
        Company_Code__c = '2100',
        Payment_Terms__c = '0001'
      ),
      new Credit_Management_Detail__c(
        Account__c = f.accId,
        Credit_Segment__c = '0001',
        Limit_Defined__c = 500
      ),
      new Partner_Function__c(
        Sales_Area__c = f.saId,
        Partner_Function__c = extraPartnerFunction(),
        Business_Partner__c = f.accId
      ),
      new Output_Tax__c(
        Account__c = f.accId,
        Sales_Area__c = f.saId,
        Tax_Condition_Type_Code__c = 'JOIG'
      ),
      new Contact(
        LastName = 'ACL Second Contact',
        AccountId = f.accId,
        OwnerId = userByName(SALES).Id
      )
    };
  }

  /** The deletable children (Sales Area last); Contact delete is outside the lock. */
  private static List<SObject> deletes(Fixture f) {
    return new List<SObject>{
      new Output_Tax__c(Id = f.otId),
      new Partner_Function__c(Id = f.pfId),
      new Company_Code_Detail__c(Id = f.ccdId),
      new Credit_Management_Detail__c(Id = f.cmdId),
      new Sales_Area__c(Id = f.saId)
    };
  }

  /** Runs one DML on one record; returns the first error message, or null when it saved. */
  private static String run(String op, SObject rec) {
    if (op == 'insert') {
      Database.SaveResult r = Database.insert(rec, false);
      return r.isSuccess() ? null : r.getErrors()[0].getMessage();
    }
    if (op == 'update') {
      Database.SaveResult ur = Database.update(rec, false);
      return ur.isSuccess() ? null : ur.getErrors()[0].getMessage();
    }
    Database.DeleteResult dr = Database.delete(rec, false);
    return dr.isSuccess() ? null : dr.getErrors()[0].getMessage();
  }

  private static String typeOf(SObject rec) {
    return rec.getSObjectType().getDescribe().getName();
  }

  private static Boolean started = false;

  /** Test.startTest() may run only once per test method; some tests chain several actions. */
  private static void startOnce() {
    if (!started) {
      started = true;
      Test.startTest();
    }
  }

  private static void assertBlocked(String username, String op, List<SObject> records) {
    startOnce();
    System.runAs(userByName(username)) {
      for (SObject rec : records) {
        String err = run(op, rec);
        Assert.isNotNull(err, op + ' of ' + typeOf(rec) + ' must be blocked');
        Assert.isTrue(
          err.contains(LOCK_TEXT),
          op + ' of ' + typeOf(rec) + ' lock message: ' + err
        );
      }
    }
  }

  private static void assertAllowed(String username, String op, List<SObject> records) {
    startOnce();
    System.runAs(userByName(username)) {
      for (SObject rec : records) {
        String err = run(op, rec);
        Assert.isNull(
          err,
          op + ' of ' + typeOf(rec) + ' must be allowed, but failed with: ' + err
        );
      }
    }
  }

  private static void assertEditsNotSaved(Fixture f) {
    Assert.areEqual(
      'Pune',
      [SELECT Incoterm_Location__c FROM Sales_Area__c WHERE Id = :f.saId]
      .Incoterm_Location__c,
      'Sales Area unchanged'
    );
    Assert.isNull(
      [SELECT Tax_Description__c FROM Output_Tax__c WHERE Id = :f.otId]
      .Tax_Description__c,
      'Output Tax unchanged'
    );
    Assert.isNull(
      [SELECT Description FROM Contact WHERE Id = :f.contactId].Description,
      'Contact unchanged'
    );
    Assert.isNull(
      [SELECT Score__c FROM Credit_Management_Detail__c WHERE Id = :f.cmdId]
      .Score__c,
      'Credit Management Detail unchanged'
    );
  }

  private static void assertEditsSaved(Fixture f) {
    Assert.areEqual(
      'Delhi',
      [SELECT Incoterm_Location__c FROM Sales_Area__c WHERE Id = :f.saId]
      .Incoterm_Location__c,
      'Sales Area changed'
    );
    Assert.areEqual(
      'Edited',
      [SELECT Tax_Description__c FROM Output_Tax__c WHERE Id = :f.otId]
      .Tax_Description__c,
      'Output Tax changed'
    );
    Assert.areEqual(
      'Edited',
      [SELECT Description FROM Contact WHERE Id = :f.contactId].Description,
      'Contact changed'
    );
  }

  private static void assertFixtureRowsExist(Fixture f, Integer expected) {
    Assert.areEqual(
      expected,
      [SELECT COUNT() FROM Sales_Area__c WHERE Id = :f.saId] +
        [SELECT COUNT() FROM Company_Code_Detail__c WHERE Id = :f.ccdId] +
        [SELECT COUNT() FROM Credit_Management_Detail__c WHERE Id = :f.cmdId] +
        [SELECT COUNT() FROM Partner_Function__c WHERE Id = :f.pfId] +
        [SELECT COUNT() FROM Output_Tax__c WHERE Id = :f.otId],
      'Fixture child rows left'
    );
  }

  // ------------------------------------------------------------------ edit blocked per pending state

  @IsTest
  static void editBlockedWhileSubmittedForApproval() {
    Fixture f = build(SUBMITTED);

    assertBlocked(SALES, 'update', edits(f));

    assertEditsNotSaved(f);
  }

  @IsTest
  static void editBlockedWhileUnderSecondaryApproval() {
    Fixture f = build(SECONDARY);

    assertBlocked(SALES, 'update', edits(f));

    assertEditsNotSaved(f);
  }

  @IsTest
  static void editBlockedWhileUnderFinalApproval() {
    Fixture f = build(FINAL_STEP);

    assertBlocked(SALES, 'update', edits(f));

    assertEditsNotSaved(f);
  }

  // ------------------------------------------------------------------ insert blocked per pending state

  @IsTest
  static void insertBlockedWhileSubmittedForApproval() {
    Fixture f = build(SUBMITTED);

    assertBlocked(SALES, 'insert', inserts(f));

    Assert.areEqual(
      1,
      [SELECT COUNT() FROM Sales_Area__c WHERE Account__c = :f.accId],
      'No second Sales Area'
    );
  }

  @IsTest
  static void insertBlockedWhileUnderSecondaryApproval() {
    Fixture f = build(SECONDARY);

    assertBlocked(SALES, 'insert', inserts(f));

    Assert.areEqual(
      1,
      [SELECT COUNT() FROM Contact WHERE AccountId = :f.accId],
      'No second Contact'
    );
  }

  @IsTest
  static void insertBlockedWhileUnderFinalApproval() {
    Fixture f = build(FINAL_STEP);

    assertBlocked(SALES, 'insert', inserts(f));

    Assert.areEqual(
      1,
      [SELECT COUNT() FROM Output_Tax__c WHERE Account__c = :f.accId],
      'No second Output Tax'
    );
  }

  // ------------------------------------------------------------------ delete blocked per pending state

  @IsTest
  static void deleteBlockedWhileSubmittedForApproval() {
    Fixture f = build(SUBMITTED);

    assertBlocked(SALES, 'delete', deletes(f));

    assertFixtureRowsExist(f, 5);
  }

  @IsTest
  static void deleteBlockedWhileUnderSecondaryApproval() {
    Fixture f = build(SECONDARY);

    assertBlocked(SALES, 'delete', deletes(f));

    assertFixtureRowsExist(f, 5);
  }

  @IsTest
  static void deleteBlockedWhileUnderFinalApproval() {
    Fixture f = build(FINAL_STEP);

    assertBlocked(SALES, 'delete', deletes(f));

    assertFixtureRowsExist(f, 5);
  }

  // ------------------------------------------------------------------ not pending: allowed

  @IsTest
  static void editAllowedWhenApproved() {
    Fixture f = build(APPROVED);

    assertAllowed(SALES, 'update', edits(f));

    assertEditsSaved(f);
  }

  @IsTest
  static void editAllowedWhenRejected() {
    Fixture f = build(REJECTED);

    assertAllowed(SALES, 'update', edits(f));

    assertEditsSaved(f);
  }

  @IsTest
  static void editAllowedWhenStatusBlank() {
    Fixture f = build(null);

    assertAllowed(SALES, 'update', edits(f));

    assertEditsSaved(f);
  }

  @IsTest
  static void insertAllowedWhenApproved() {
    Fixture f = build(APPROVED);

    assertAllowed(SALES, 'insert', inserts(f));

    Assert.areEqual(
      2,
      [SELECT COUNT() FROM Sales_Area__c WHERE Account__c = :f.accId],
      'Second Sales Area saved'
    );
    Assert.areEqual(
      2,
      [SELECT COUNT() FROM Contact WHERE AccountId = :f.accId],
      'Second Contact saved'
    );
  }

  @IsTest
  static void insertAllowedWhenRejected() {
    Fixture f = build(REJECTED);

    assertAllowed(SALES, 'insert', inserts(f));

    Assert.areEqual(
      2,
      [SELECT COUNT() FROM Output_Tax__c WHERE Account__c = :f.accId],
      'Second Output Tax saved'
    );
  }

  @IsTest
  static void insertAllowedWhenStatusBlank() {
    Fixture f = build(null);

    assertAllowed(SALES, 'insert', inserts(f));

    Assert.areEqual(
      2,
      [SELECT COUNT() FROM Company_Code_Detail__c WHERE Account__c = :f.accId],
      'Second Company Code Detail saved'
    );
  }

  @IsTest
  static void deleteAllowedWhenApproved() {
    Fixture f = build(APPROVED);

    assertAllowed(SALES, 'delete', deletes(f));

    assertFixtureRowsExist(f, 0);
  }

  @IsTest
  static void deleteAllowedWhenRejected() {
    Fixture f = build(REJECTED);

    assertAllowed(SALES, 'delete', deletes(f));

    assertFixtureRowsExist(f, 0);
  }

  @IsTest
  static void deleteAllowedWhenStatusBlank() {
    Fixture f = build(null);

    assertAllowed(SALES, 'delete', deletes(f));

    assertFixtureRowsExist(f, 0);
  }

  // ------------------------------------------------------------------ System Administrator blocked, integration profile exempt

  @IsTest
  static void systemAdministratorIsBlockedFromEditingWhilePending() {
    Fixture f = build(SECONDARY);

    assertBlocked(ADMIN_USER, 'update', edits(f));

    assertEditsNotSaved(f);
  }

  @IsTest
  static void systemAdministratorIsBlockedFromInsertingWhilePending() {
    Fixture f = build(FINAL_STEP);

    assertBlocked(ADMIN_USER, 'insert', inserts(f));

    Assert.areEqual(
      1,
      [SELECT COUNT() FROM Sales_Area__c WHERE Account__c = :f.accId],
      'No second Sales Area'
    );
    Assert.areEqual(
      1,
      [SELECT COUNT() FROM Contact WHERE AccountId = :f.accId],
      'No second Contact'
    );
  }

  @IsTest
  static void systemAdministratorIsBlockedFromDeletingWhilePending() {
    Fixture f = build(SUBMITTED);

    assertBlocked(ADMIN_USER, 'delete', deletes(f));

    assertFixtureRowsExist(f, 5);
  }

  @IsTest
  static void integrationProfileEditsAndDeletesWhilePending() {
    // Child objects only: the integration user cannot get Account/Contact access in a test (licence), and the
    // Account approval status is not its concern. Same exemption as the SAP sync of terms (AccountTermsReapprovalTest).
    Fixture f = build(SUBMITTED);
    List<SObject> childEdits = edits(f);
    childEdits.remove(5); // Contact

    assertAllowed(INTEG, 'update', childEdits);
    assertAllowed(INTEG, 'delete', deletes(f));

    assertFixtureRowsExist(f, 0);
  }

  // ------------------------------------------------------------------ bulk

  @IsTest
  static void bulkUpdateAcrossPendingAndNonPendingAccountsFailsOnlyPendingRows() {
    Account pending = insertAccount(SECONDARY); // inserted blank, locked after its Output Taxes exist
    Account decided = insertAccount(APPROVED);
    List<Output_Tax__c> taxes = new List<Output_Tax__c>();
    for (Integer i = 0; i < BULK_COUNT; i++) {
      taxes.add(
        new Output_Tax__c(
          Account__c = Math.mod(i, 2) == 0 ? pending.Id : decided.Id,
          Tax_Condition_Type_Code__c = 'JOCG'
        )
      );
    }
    System.runAs(userByName(ADMIN_USER)) {
      insert taxes;
    }
    lockAccount(pending.Id, SECONDARY);
    List<Output_Tax__c> changes = new List<Output_Tax__c>();
    for (Output_Tax__c t : taxes) {
      changes.add(new Output_Tax__c(Id = t.Id, Tax_Description__c = 'Bulk'));
    }

    List<Database.SaveResult> results;
    Test.startTest();
    System.runAs(userByName(SALES)) {
      results = Database.update(changes, false); // one DML across the 200-record chunk boundary
    }
    Test.stopTest();

    Integer failed = 0;
    Integer saved = 0;
    for (Integer i = 0; i < results.size(); i++) {
      Boolean pendingRow = taxes[i].Account__c == pending.Id;
      if (results[i].isSuccess()) {
        saved++;
        Assert.isFalse(pendingRow, 'Row of the pending account must not save: ' + i);
      } else {
        failed++;
        Assert.isTrue(pendingRow, 'Row of the decided account must save: ' + i);
        Assert.isTrue(
          results[i].getErrors()[0].getMessage().contains(LOCK_TEXT),
          'Lock message: ' + results[i].getErrors()[0].getMessage()
        );
      }
    }
    Assert.areEqual(126, failed, 'Every row of the pending account fails');
    Assert.areEqual(125, saved, 'Every row of the decided account saves');
    Assert.areEqual(
      125,
      [SELECT COUNT() FROM Output_Tax__c WHERE Account__c = :decided.Id AND Tax_Description__c = 'Bulk'],
      'Decided account rows saved'
    );
    Assert.areEqual(
      0,
      [SELECT COUNT() FROM Output_Tax__c WHERE Account__c = :pending.Id AND Tax_Description__c = 'Bulk'],
      'Pending account rows untouched'
    );
  }
}