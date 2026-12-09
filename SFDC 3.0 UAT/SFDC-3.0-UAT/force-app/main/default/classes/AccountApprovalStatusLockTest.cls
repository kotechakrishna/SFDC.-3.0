/**
 * UFRS Account 21 / 58: Account validation rules Approval_Status_Locked_During_Approval (who may set which status)
 * and Lock_During_Approval (acc-58 hard lock: nothing on a pending account can change, System Administrator
 * included).
 * Status rule: sales users may only submit a new, rejected or approved (terms change re-approval, UFRS Account 58)
 * account; admins may also set Approved / Rejected directly; nobody may re-submit while a request is pending.
 * Hard lock: while the PRIOR status is Submitted For Approval / Under Secondary Approval / Under Final Approval every
 * save is blocked for sales users and admins alike, except an exit to Rejected, the partner-sync flags and the
 * consolidated Line of Business recalculation (and the SAP integration profile / automation, not testable here).
 * Approval-engine field updates skip validation rules, so real approvals must still move Approval_Status__c.
 * Where both rules fire only one message is reported, so pending priors are asserted on the shared prefix.
 */
@IsTest
private class AccountApprovalStatusLockTest {
  private static final String SALES = 'asl.sales@acc21test.invalid';
  private static final String ADMIN = 'asl.admin@acc21test.invalid';
  private static final String APPR1 = 'asl.appr1@acc21test.invalid';
  private static final String APPR2 = 'asl.appr2@acc21test.invalid';
  private static final String APPR3 = 'asl.appr3@acc21test.invalid';
  private static final String SUBMITTED = 'Submitted For Approval';
  private static final String SECONDARY = 'Under Secondary Approval';
  private static final String FINAL_LEVEL = 'Under Final Approval';
  private static final String APPROVED = 'Approved';
  private static final String REJECTED = 'Rejected';
  private static final String VR_TEXT = 'This account is under approval or already decided.';
  // start shared by the status rule message and the hard lock message
  private static final String LOCK_PREFIX = 'This account is under approval';
  private static final String HARD_LOCK_TEXT = 'This account is under approval. Nothing on it can be changed until the approvers decide, or the request is recalled.';
  private static final Integer BULK_COUNT = 251;

  private static Integer seq = 0;

  @TestSetup
  static void setup() {
    System.runAs(new User(Id = UserInfo.getUserId())) {
      Id adminProfileId = profileId('System Administrator'); // not 'admin': Apex names are case-insensitive and ADMIN is the username constant
      insert new List<User>{
        newUser(profileId('PGP Minimum Access Profile'), SALES, 'aslsal'),
        newUser(adminProfileId, ADMIN, 'asladm'),
        newUser(adminProfileId, APPR1, 'aslap1'),
        newUser(adminProfileId, APPR2, 'aslap2'),
        newUser(adminProfileId, APPR3, 'aslap3')
      };
      insert new PermissionSetAssignment(
        AssigneeId = user(SALES).Id,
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

  // ------------------------------------------------------------------ helpers

  private static Id profileId(String name) {
    return [SELECT Id FROM Profile WHERE Name = :name LIMIT 1].Id;
  }

  private static User newUser(Id profId, String username, String alias) {
    return new User(
      ProfileId = profId,
      Username = username,
      Email = username,
      LastName = 'StatusLock',
      Alias = alias,
      TimeZoneSidKey = 'GMT',
      LocaleSidKey = 'en_US',
      EmailEncodingKey = 'UTF-8',
      LanguageLocaleKey = 'en_US'
    );
  }

  private static User user(String username) {
    return [SELECT Id FROM User WHERE Username = :username LIMIT 1];
  }

  private static Id rtId(String devName) {
    return Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName()
      .get(devName)
      .getRecordTypeId();
  }

  /** Branch owned by the sales user, inserted with the given prior Approval Status (ISNEW skips the rule). */
  private static Account account(String priorStatus) {
    seq++;
    Account a = new Account(
      Name = 'ASL Account ' + seq,
      Country__c = 'IN',
      RecordTypeId = rtId('Branch'),
      OwnerId = user(SALES).Id,
      Approval_Status__c = priorStatus
    );
    insert a;
    return a;
  }

  private static Boolean isPending(String status) {
    return status == SUBMITTED || status == SECONDARY || status == FINAL_LEVEL;
  }

  private static String status(Id accId) {
    return [SELECT Approval_Status__c FROM Account WHERE Id = :accId]
    .Approval_Status__c;
  }

  private static void changeAs(String username, Id accId, String newStatus) {
    System.runAs(user(username)) {
      update new Account(Id = accId, Approval_Status__c = newStatus);
    }
  }

  private static void assertBlocked(
    String username,
    String prior,
    String target
  ) {
    Account a = account(prior);
    String msg;
    try {
      changeAs(username, a.Id, target);
    } catch (DmlException e) {
      msg = e.getMessage();
    }
    Assert.isNotNull(msg, prior + ' -> ' + target + ' must be blocked');
    // pending prior: the hard lock and/or the status rule fire, either message starts with the prefix
    Assert.isTrue(
      msg.contains(isPending(prior) ? LOCK_PREFIX : VR_TEXT),
      'Validation rule message expected, got: ' + msg
    );
    Assert.areEqual(
      prior,
      status(a.Id),
      'Approval Status unchanged after the blocked ' +
        prior +
        ' -> ' +
        target
    );
  }

  private static void assertAllowed(
    String username,
    String prior,
    String target
  ) {
    Account a = account(prior);
    changeAs(username, a.Id, target);
    Assert.areEqual(
      target,
      status(a.Id),
      prior + ' -> ' + target + ' allowed for ' + username
    );
  }

  // ------------------------------------------------------------------ sales user

  @IsTest
  static void salesCanSubmitAccountWithBlankStatus() {
    assertAllowed(SALES, null, SUBMITTED);
  }

  @IsTest
  static void salesCanResubmitRejectedAccount() {
    assertAllowed(SALES, REJECTED, SUBMITTED);
  }

  @IsTest
  static void salesCannotSetApprovedDirectly() {
    assertBlocked(SALES, null, APPROVED);
  }

  @IsTest
  static void salesCannotSetRejectedDirectly() {
    assertBlocked(SALES, null, REJECTED);
  }

  @IsTest
  static void salesCannotSetUnderSecondaryApprovalDirectly() {
    assertBlocked(SALES, null, SECONDARY);
  }

  // UFRS Account 58: an approved account may be sent back to approval (terms change)
  @IsTest
  static void salesCanResubmitApprovedAccount() {
    assertAllowed(SALES, APPROVED, SUBMITTED);
  }

  @IsTest
  static void salesCannotMoveApprovedAccountToRejected() {
    assertBlocked(SALES, APPROVED, REJECTED);
  }

  @IsTest
  static void salesCannotMoveApprovedAccountToUnderFinalApproval() {
    assertBlocked(SALES, APPROVED, FINAL_LEVEL);
  }

  @IsTest
  static void salesCannotResubmitWhilePending() {
    assertBlocked(SALES, SECONDARY, SUBMITTED);
  }

  // ------------------------------------------------------------------ admin

  @IsTest
  static void adminCanSetApprovedDirectly() {
    assertAllowed(ADMIN, null, APPROVED);
  }

  @IsTest
  static void adminCanSetRejectedDirectly() {
    assertAllowed(ADMIN, SECONDARY, REJECTED);
  }

  @IsTest
  static void adminCanResubmitApprovedAccount() {
    assertAllowed(ADMIN, APPROVED, SUBMITTED);
  }

  @IsTest
  static void adminCannotResubmitWhileUnderSecondaryApproval() {
    assertBlocked(ADMIN, SECONDARY, SUBMITTED);
  }

  @IsTest
  static void adminCannotResubmitWhileUnderFinalApproval() {
    assertBlocked(ADMIN, FINAL_LEVEL, SUBMITTED);
  }

  // Prior Submitted -> Submitted is not a change, so it is covered through the other two pending priors above.

  @IsTest
  static void insertWithSubmittedForApprovalIsAllowed() {
    Account a;
    System.runAs(user(ADMIN)) {
      a = account(SUBMITTED);
    }
    Assert.areEqual(SUBMITTED, status(a.Id), 'Insert with Submitted allowed');
  }

  /** Edits Description as the given user on an account in each pending state; every save must hit the hard lock. */
  private static void assertDescriptionEditBlockedWhilePending(String username) {
    for (String pendingStatus : new List<String>{ SUBMITTED, SECONDARY, FINAL_LEVEL }) {
      Account a = account(pendingStatus);
      String msg;
      System.runAs(user(username)) {
        try {
          update new Account(Id = a.Id, Description = 'edited while pending');
        } catch (DmlException e) {
          msg = e.getMessage();
        }
      }
      Assert.isNotNull(msg, 'Edit while ' + pendingStatus + ' must be blocked for ' + username);
      Assert.isTrue(msg.contains(HARD_LOCK_TEXT), 'Hard lock message expected, got: ' + msg);
      Assert.isNull(
        [SELECT Description FROM Account WHERE Id = :a.Id].Description,
        'Description unchanged while ' + pendingStatus
      );
      Assert.areEqual(pendingStatus, status(a.Id), 'Status untouched');
    }
  }

  @IsTest
  static void salesEditOnPendingAccountBlocked() {
    assertDescriptionEditBlockedWhilePending(SALES);
  }

  @IsTest
  static void adminEditOnPendingAccountBlocked() {
    assertDescriptionEditBlockedWhilePending(ADMIN);
  }

  @IsTest
  static void adminCannotSetApprovedFromPending() {
    // the status rule lets an admin approve directly, the hard lock does not while a request is pending
    assertBlocked(ADMIN, SECONDARY, APPROVED);
  }

  @IsTest
  static void rejectedExitWithAnotherFieldAllowed() {
    Account a = account(SECONDARY);

    System.runAs(user(ADMIN)) {
      update new Account(
        Id = a.Id,
        Approval_Status__c = REJECTED,
        Description = 'rejected with a comment'
      );
    }

    Account r = [SELECT Approval_Status__c, Description FROM Account WHERE Id = :a.Id];
    Assert.areEqual(REJECTED, r.Approval_Status__c, 'Exit to Rejected allowed');
    Assert.areEqual(
      'rejected with a comment',
      r.Description,
      'The other field saved in the same update'
    );
  }

  @IsTest
  static void partnerSyncFlagChangeOnPendingAllowed() {
    Account a = account(SECONDARY);

    System.runAs(user(ADMIN)) {
      update new Account(
        Id = a.Id,
        Partner_Sync_Pending__c = true,
        SAP_Partner_Synced__c = true
      );
    }

    Account r = [
      SELECT Partner_Sync_Pending__c, SAP_Partner_Synced__c, Approval_Status__c
      FROM Account
      WHERE Id = :a.Id
    ];
    Assert.isTrue(r.Partner_Sync_Pending__c, 'Partner Sync Pending saved on a pending account');
    Assert.isTrue(r.SAP_Partner_Synced__c, 'SAP partner synced saved on a pending account');
    Assert.areEqual(SECONDARY, r.Approval_Status__c, 'Status untouched');
  }

  @IsTest
  static void consolidatedLobChangeOnPendingAllowed() {
    Account a = account(FINAL_LEVEL);

    System.runAs(user(ADMIN)) {
      update new Account(Id = a.Id, Consolidated_Line_of_Business__c = 'Cosmetic & Perfume (CP)');
    }

    Account r = [SELECT Consolidated_Line_of_Business__c, Approval_Status__c FROM Account WHERE Id = :a.Id];
    Assert.areEqual(
      'Cosmetic & Perfume (CP)',
      r.Consolidated_Line_of_Business__c,
      'LOB recalculation saved on a pending account'
    );
    Assert.areEqual(FINAL_LEVEL, r.Approval_Status__c, 'Status untouched');
  }

  @IsTest
  static void bulkUpdateAcrossPendingAndNonPendingAccountsFailsOnlyPendingRows() {
    List<Account> accounts = new List<Account>();
    for (Integer i = 0; i < BULK_COUNT; i++) {
      accounts.add(
        new Account(
          Name = 'ASL Bulk ' + i,
          Country__c = 'IN',
          RecordTypeId = rtId('Branch'),
          OwnerId = user(SALES).Id,
          Approval_Status__c = Math.mod(i, 2) == 0 ? SECONDARY : APPROVED
        )
      );
    }
    insert accounts; // ISNEW skips the lock, so accounts can be inserted already pending
    List<Account> changes = new List<Account>();
    for (Account a : accounts) {
      changes.add(new Account(Id = a.Id, Description = 'bulk'));
    }

    List<Database.SaveResult> results;
    Test.startTest();
    System.runAs(user(ADMIN)) {
      results = Database.update(changes, false); // one DML across the 200-record chunk boundary
    }
    Test.stopTest();

    Integer failed = 0;
    Integer saved = 0;
    for (Integer i = 0; i < results.size(); i++) {
      Boolean pendingRow = accounts[i].Approval_Status__c == SECONDARY;
      if (results[i].isSuccess()) {
        saved++;
        Assert.isFalse(pendingRow, 'Pending account must not save: ' + i);
      } else {
        failed++;
        Assert.isTrue(pendingRow, 'Non-pending account must save: ' + i);
        Assert.isTrue(
          results[i].getErrors()[0].getMessage().contains(HARD_LOCK_TEXT),
          'Lock message: ' + results[i].getErrors()[0].getMessage()
        );
      }
    }
    Assert.areEqual(126, failed, 'Every pending account fails');
    Assert.areEqual(125, saved, 'Every approved account saves');
    Set<Id> ids = new Map<Id, Account>(accounts).keySet();
    Integer changed = 0;
    for (Account a : [SELECT Description FROM Account WHERE Id IN :ids]) {
      if (a.Description == 'bulk') {
        changed++;
      }
    }
    Assert.areEqual(125, changed, 'Only the approved accounts changed');
  }

  // ------------------------------------------------------------------ real approval engine

  private static Account pendingWithApprovers() {
    seq++;
    Account a = new Account(
      Name = 'ASL Approval ' + seq,
      Country__c = 'IN',
      RecordTypeId = rtId('Branch'),
      Approval_Status__c = SUBMITTED,
      Approver_1__c = user(APPR1).Id,
      Approver_2__c = user(APPR2).Id,
      Approver_3__c = user(APPR3).Id
    );
    insert a;
    return a;
  }

  private static void submit(Id accId) {
    Approval.ProcessSubmitRequest req = new Approval.ProcessSubmitRequest();
    req.setObjectId(accId);
    req.setSubmitterId(UserInfo.getUserId());
    req.setProcessDefinitionNameOrId('Multi_Level_Account_Approval_Process');
    req.setSkipEntryCriteria(false);
    Approval.ProcessResult res = Approval.process(req);
    Assert.isTrue(res.isSuccess(), 'Submitted: ' + res.getErrors());
  }

  private static void decide(Id accId, String approver, String action) {
    ProcessInstanceWorkitem item = [
      SELECT Id
      FROM ProcessInstanceWorkitem
      WHERE ProcessInstance.TargetObjectId = :accId
    ];
    System.runAs(user(approver)) {
      Approval.ProcessWorkitemRequest req = new Approval.ProcessWorkitemRequest();
      req.setWorkitemId(item.Id);
      req.setAction(action);
      req.setComments('status lock test');
      Approval.ProcessResult res = Approval.process(req);
      Assert.isTrue(res.isSuccess(), action + ' by ' + approver);
    }
  }

  @IsTest
  static void approvalEngineApprovalStillMovesApprovalStatus() {
    Account a = pendingWithApprovers();
    Test.startTest();
    submit(a.Id);
    decide(a.Id, APPR1, 'Approve');
    Assert.areEqual(
      SECONDARY,
      status(a.Id),
      'Approver 1 approval: the field update skips the validation rule'
    );
    decide(a.Id, APPR2, 'Approve');
    decide(a.Id, APPR3, 'Approve');
    Test.stopTest();
    Assert.areEqual(APPROVED, status(a.Id), 'Final approval sets Approved');
  }

  @IsTest
  static void approvalEngineRejectionStillMovesApprovalStatus() {
    Account a = pendingWithApprovers();
    Test.startTest();
    submit(a.Id);
    decide(a.Id, APPR1, 'Reject');
    Test.stopTest();
    Assert.areEqual(REJECTED, status(a.Id), 'Rejection sets Rejected');
  }
}