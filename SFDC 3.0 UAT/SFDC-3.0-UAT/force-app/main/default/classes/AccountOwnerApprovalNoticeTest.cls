/**
 * UFRS Account 21: owner approval notices - AccountOwnerApprovalNoticeController, the
 * AccountOwnerApprovalNotice component and the five VF email templates that wrap it.
 * The rejection data (ProcessInstanceStep cannot be inserted) comes through the mockSteps seam.
 */
@IsTest
private class AccountOwnerApprovalNoticeTest {
  private static final String APPR1 = 'aon.appr1@acc21test.invalid';
  private static final String APPR2 = 'aon.appr2@acc21test.invalid';
  private static final String APPR3 = 'aon.appr3@acc21test.invalid';
  private static final String OWNER_FIRST = 'aon.ownerf@acc21test.invalid';
  private static final String OWNER_LAST = 'aon.ownerl@acc21test.invalid';
  private static final String PI_OLD = '04g000000000001AAA';
  private static final String PI_NEW = '04g000000000002AAA';
  private static final String SECONDARY = 'Under Secondary Approval';
  private static final String FINAL_LEVEL = 'Under Final Approval';

  private static Integer seq = 0;

  @TestSetup
  static void setup() {
    System.runAs(new User(Id = UserInfo.getUserId())) {
      Id admin = profileId('System Administrator');
      Id sales = profileId('PGP Minimum Access Profile');
      insert new List<User>{
        newUser(admin, APPR1, 'aonap1', 'Asha', 'NoticeApproverOne'),
        newUser(admin, APPR2, 'aonap2', 'Ben', 'NoticeApproverTwo'),
        newUser(admin, APPR3, 'aonap3', 'Cara', 'NoticeApproverThree'),
        newUser(sales, OWNER_FIRST, 'aonowf', 'Olive', 'NoticeOwner'),
        newUser(sales, OWNER_LAST, 'aonowl', null, 'NoticeLastOnly')
      };
      insert new PermissionSetAssignment(
        AssigneeId = user(OWNER_FIRST).Id,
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

  private static User newUser(
    Id profId,
    String username,
    String alias,
    String first,
    String last
  ) {
    return new User(
      ProfileId = profId,
      Username = username,
      Email = username,
      FirstName = first,
      LastName = last,
      Alias = alias,
      TimeZoneSidKey = 'GMT',
      LocaleSidKey = 'en_US',
      EmailEncodingKey = 'UTF-8',
      LanguageLocaleKey = 'en_US'
    );
  }

  private static User user(String username) {
    return [
      SELECT Id, Name
      FROM User
      WHERE Username = :username
      LIMIT 1
    ];
  }

  private static Id rtId(String devName) {
    return Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName()
      .get(devName)
      .getRecordTypeId();
  }

  private static String label(Schema.SObjectField f, String value) {
    for (Schema.PicklistEntry e : f.getDescribe().getPicklistValues()) {
      if (e.getValue() == value) {
        return e.getLabel();
      }
    }
    return null;
  }

  /** Branch owned by the first-name owner; approvers set per flag (LOB left blank so the matrix keeps them). */
  private static Account account(
    Boolean a1,
    Boolean a2,
    Boolean a3,
    String approvalStatus
  ) {
    seq++;
    Account a = new Account(
      Name = 'AON Account ' + seq,
      Country__c = 'IN',
      RecordTypeId = rtId('Branch'),
      OwnerId = user(OWNER_FIRST).Id,
      Approval_Status__c = approvalStatus,
      Approver_1__c = a1 ? user(APPR1).Id : null,
      Approver_2__c = a2 ? user(APPR2).Id : null,
      Approver_3__c = a3 ? user(APPR3).Id : null
    );
    insert a;
    return a;
  }

  private static Account fullAccount() {
    return account(true, true, true, null);
  }

  private static AccountOwnerApprovalNoticeController ctl(
    Id accId,
    String event
  ) {
    AccountOwnerApprovalNoticeController c = new AccountOwnerApprovalNoticeController();
    c.accountId = accId;
    c.noticeEvent = event;
    return c;
  }

  private static List<String> states(AccountOwnerApprovalNoticeController c) {
    List<String> out = new List<String>();
    for (AccountOwnerApprovalNoticeController.Step s : c.getSteps()) {
      out.add(s.state);
    }
    return out;
  }

  private static ProcessInstanceStep stepRec(
    String instanceId,
    String status,
    String actorName,
    String comments
  ) {
    Map<String, Object> m = new Map<String, Object>{
      'attributes' => new Map<String, Object>{ 'type' => 'ProcessInstanceStep' },
      'ProcessInstanceId' => instanceId,
      'StepStatus' => status,
      'Comments' => comments
    };
    if (actorName != null) {
      m.put(
        'Actor',
        new Map<String, Object>{
          'attributes' => new Map<String, Object>{ 'type' => 'User' },
          'Name' => actorName
        }
      );
    }
    return (ProcessInstanceStep) JSON.deserialize(
      JSON.serialize(m),
      ProcessInstanceStep.class
    );
  }

  private static void assertEvent(
    String event,
    String badge,
    String bg,
    String fg,
    String border,
    List<String> expectedStates,
    Boolean showNext
  ) {
    Account a = fullAccount();
    AccountOwnerApprovalNoticeController c = ctl(a.Id, event);
    Assert.areEqual(badge, c.getBadgeText(), event + ': badge text');
    Assert.areEqual(bg, c.getBadgeBackground(), event + ': badge background');
    Assert.areEqual(fg, c.getBadgeColor(), event + ': badge colour');
    Assert.areEqual(border, c.getBadgeBorder(), event + ': badge border');
    Assert.areEqual(expectedStates, states(c), event + ': step states');
    Assert.areEqual(showNext, c.getShowNext(), event + ': showNext');
  }

  // ------------------------------------------------------------------ per event

  @IsTest
  static void submittedEventShowsUnderApproval() {
    assertEvent(
      'SUBMITTED',
      'Under Approval',
      '#FFF4E5',
      '#9A5B00',
      '#F5C26B',
      new List<String>{ 'wait', 'pending', 'pending' },
      false
    );
    Account a = fullAccount();
    Assert.areEqual(
      'Your account has been submitted for approval. We\'ll let you know as each approver responds.',
      ctl(a.Id, 'SUBMITTED').getMessage(),
      'Submitted message'
    );
  }

  @IsTest
  static void step1EventShowsStepOneApproved() {
    assertEvent(
      'STEP1',
      'Step 1 of 3 approved',
      '#E8F3FC',
      '#0176D3',
      '#A9CDEF',
      new List<String>{ 'ok', 'wait', 'pending' },
      false
    );
    Account a = fullAccount();
    Assert.areEqual(
      'Asha NoticeApproverOne approved your account. It is now with Ben NoticeApproverTwo.',
      ctl(a.Id, 'STEP1').getMessage(),
      'Step 1 message'
    );
  }

  @IsTest
  static void step2EventShowsStepTwoApproved() {
    assertEvent(
      'STEP2',
      'Step 2 of 3 approved',
      '#E8F3FC',
      '#0176D3',
      '#A9CDEF',
      new List<String>{ 'ok', 'ok', 'wait' },
      false
    );
    Account a = fullAccount();
    Assert.areEqual(
      'Ben NoticeApproverTwo approved your account. It is now with Cara NoticeApproverThree for the final decision.',
      ctl(a.Id, 'STEP2').getMessage(),
      'Step 2 message'
    );
  }

  @IsTest
  static void approvedEventShowsNextStep() {
    assertEvent(
      'APPROVED',
      'Approved',
      '#EBF7EE',
      '#2E844A',
      '#A8D5B5',
      new List<String>{ 'ok', 'ok', 'ok' },
      true
    );
    Account a = fullAccount();
    AccountOwnerApprovalNoticeController c = ctl(a.Id, 'APPROVED');
    Assert.areEqual(
      'Good news — all approvers have approved your account.',
      c.getMessage(),
      'Approved message'
    );
    Assert.areEqual(
      'Next: the account moves to Activation Pending and can be synced to SAP.',
      c.getNextText(),
      'Next text'
    );
  }

  @IsTest
  static void rejectedEventShowsRejectedBadge() {
    AccountOwnerApprovalNoticeController.mockSteps = new List<ProcessInstanceStep>{
      stepRec(PI_OLD, 'Rejected', 'Asha NoticeApproverOne', 'Incomplete')
    };
    assertEvent(
      'REJECTED',
      'Rejected',
      '#FDECEE',
      '#BA0517',
      '#F0A8AF',
      new List<String>{ 'rejected', 'pending', 'pending' },
      false
    );
  }

  @IsTest
  static void unknownBlankAndNullEventsFallBackToSubmitted() {
    Account a = fullAccount();
    for (String e : new List<String>{ 'NOPE', '', '   ', null }) {
      AccountOwnerApprovalNoticeController c = ctl(a.Id, e);
      Assert.areEqual(
        'SUBMITTED',
        c.getEventKey(),
        'Event "' + e + '" falls back to SUBMITTED'
      );
      Assert.areEqual('Under Approval', c.getBadgeText(), 'Badge for ' + e);
    }
  }

  @IsTest
  static void eventIsTrimmedAndCaseInsensitive() {
    Account a = fullAccount();
    Assert.areEqual(
      'STEP2',
      ctl(a.Id, ' step2 ').getEventKey(),
      'Lower-case padded event is normalised'
    );
  }

  // ------------------------------------------------------------------ approver rows

  @IsTest
  static void blankApproverRowIsHiddenAndNumberingKept() {
    Account a = account(true, false, true, null);
    AccountOwnerApprovalNoticeController c = ctl(a.Id, 'SUBMITTED');
    List<AccountOwnerApprovalNoticeController.Step> rows = c.getSteps();
    Assert.areEqual(2, rows.size(), 'Approver 2 row hidden');
    Assert.areEqual(1, rows[0].num, 'First row is Approver 1');
    Assert.areEqual(3, rows[1].num, 'Second row keeps number 3');
    Assert.areEqual('Cara NoticeApproverThree', rows[1].name, 'Approver 3 name');
  }

  @IsTest
  static void step1WithApprover2BlankFallsBackToGenericName() {
    Account a = account(true, false, true, null);
    Assert.areEqual(
      'Asha NoticeApproverOne approved your account. It is now with Approver 2.',
      ctl(a.Id, 'STEP1').getMessage(),
      'Message falls back to "Approver 2"'
    );
  }

  @IsTest
  static void stepRowFormatting() {
    Account a = fullAccount();
    String tick = String.fromCharArray(new List<Integer>{ 10003 });
    String cross = String.fromCharArray(new List<Integer>{ 10005 });
    AccountOwnerApprovalNoticeController.mockSteps = new List<ProcessInstanceStep>{
      stepRec(PI_OLD, 'Rejected', 'X', null),
      stepRec(PI_OLD, 'Approved', 'Y', null)
    };
    List<AccountOwnerApprovalNoticeController.Step> rows = ctl(a.Id, 'REJECTED')
      .getSteps(); // [ok, rejected, pending]
    Assert.areEqual(tick, rows[0].getSymbol(), 'ok symbol');
    Assert.areEqual('#17a34a', rows[0].getDotBackground(), 'ok dot');
    Assert.areEqual('Approved', rows[0].getStateLabel(), 'ok label');
    Assert.areEqual('#17723a', rows[0].getStateColor(), 'ok state colour');
    Assert.areEqual(cross, rows[1].getSymbol(), 'rejected symbol');
    Assert.areEqual('#dc2626', rows[1].getDotBackground(), 'rejected dot');
    Assert.areEqual('Rejected', rows[1].getStateLabel(), 'rejected label');
    Assert.areEqual('#b42318', rows[1].getStateColor(), 'rejected state colour');
    Assert.areEqual('3', rows[2].getSymbol(), 'pending symbol is its number');
    Assert.areEqual('#e5e7eb', rows[2].getDotBackground(), 'pending dot');
    Assert.areEqual('#6b7280', rows[2].getDotColor(), 'pending dot text');
    Assert.areEqual('#6b7280', rows[2].getTextColor(), 'pending text');
    Assert.areEqual('', rows[2].getStateLabel(), 'pending label empty');
    List<AccountOwnerApprovalNoticeController.Step> sub = ctl(a.Id, 'SUBMITTED')
      .getSteps();
    Assert.areEqual('#f59e0b', sub[0].getDotBackground(), 'wait dot');
    Assert.areEqual(
      'Waiting for review',
      sub[0].getStateLabel(),
      'wait label'
    );
    Assert.areEqual('#9a5b00', sub[0].getStateColor(), 'wait state colour');
    Assert.areEqual('#ffffff', sub[0].getDotColor(), 'wait dot text');
    Assert.areEqual('#111827', sub[0].getTextColor(), 'wait text');
  }

  // ------------------------------------------------------------------ rejection

  @IsTest
  static void rejectedAtStepOne() {
    Account a = fullAccount();
    AccountOwnerApprovalNoticeController.mockSteps = new List<ProcessInstanceStep>{
      stepRec(PI_NEW, 'Rejected', 'Asha NoticeApproverOne', 'Missing GST')
    };
    AccountOwnerApprovalNoticeController c = ctl(a.Id, 'REJECTED');
    Assert.areEqual(
      'Asha NoticeApproverOne rejected your account.',
      c.getMessage(),
      'Rejector named'
    );
    Assert.areEqual(
      new List<String>{ 'rejected', 'pending', 'pending' },
      states(c),
      'Rejected at step 1'
    );
    Assert.isTrue(c.getShowReason(), 'Reason box shown');
    Assert.areEqual('Reason: Missing GST', c.getReason(), 'Reason text');
    Assert.isTrue(c.getIsRejected(), 'isRejected');
  }

  @IsTest
  static void rejectedAtStepTwo() {
    Account a = fullAccount();
    AccountOwnerApprovalNoticeController.mockSteps = new List<ProcessInstanceStep>{
      stepRec(PI_NEW, 'Rejected', 'Ben NoticeApproverTwo', 'No'),
      stepRec(PI_NEW, 'Approved', 'Asha NoticeApproverOne', null)
    };
    Assert.areEqual(
      new List<String>{ 'ok', 'rejected', 'pending' },
      states(ctl(a.Id, 'REJECTED')),
      'Rejected at step 2'
    );
  }

  @IsTest
  static void rejectedAtStepThree() {
    Account a = fullAccount();
    AccountOwnerApprovalNoticeController.mockSteps = new List<ProcessInstanceStep>{
      stepRec(PI_NEW, 'Rejected', 'Cara NoticeApproverThree', 'No'),
      stepRec(PI_NEW, 'Approved', 'Ben NoticeApproverTwo', null),
      stepRec(PI_NEW, 'Approved', 'Asha NoticeApproverOne', null)
    };
    Assert.areEqual(
      new List<String>{ 'ok', 'ok', 'rejected' },
      states(ctl(a.Id, 'REJECTED')),
      'Rejected at step 3'
    );
  }

  @IsTest
  static void rejectedWithoutCommentHidesReasonBox() {
    Account a = fullAccount();
    for (String comment : new List<String>{ null, '', '  ' }) {
      AccountOwnerApprovalNoticeController.mockSteps = new List<ProcessInstanceStep>{
        stepRec(PI_NEW, 'Rejected', 'Asha NoticeApproverOne', comment)
      };
      Assert.isFalse(
        ctl(a.Id, 'REJECTED').getShowReason(),
        'No reason box for comment "' + comment + '"'
      );
    }
  }

  @IsTest
  static void rejectorWithoutActorUsesApproverLookupName() {
    Account a = fullAccount();
    AccountOwnerApprovalNoticeController.mockSteps = new List<ProcessInstanceStep>{
      stepRec(PI_NEW, 'Rejected', null, 'x'),
      stepRec(PI_NEW, 'Approved', null, null)
    };
    Assert.areEqual(
      'Ben NoticeApproverTwo rejected your account.',
      ctl(a.Id, 'REJECTED').getMessage(),
      'No actor: the step approver on the account is named'
    );
  }

  @IsTest
  static void rejectorNameFallsBackToApproverN() {
    Account a = account(true, false, true, null);
    AccountOwnerApprovalNoticeController.mockSteps = new List<ProcessInstanceStep>{
      stepRec(PI_NEW, 'Rejected', null, null),
      stepRec(PI_NEW, 'Approved', null, null)
    };
    Assert.areEqual(
      'Approver 2 rejected your account.',
      ctl(a.Id, 'REJECTED').getMessage(),
      'No actor and no Approver 2 lookup: generic name'
    );
  }

  @IsTest
  static void olderProcessInstanceIsIgnored() {
    Account a = fullAccount();
    // newest first: latest request rejected at step 1; the older request had two approvals
    AccountOwnerApprovalNoticeController.mockSteps = new List<ProcessInstanceStep>{
      stepRec(PI_NEW, 'Rejected', 'Asha NoticeApproverOne', 'again'),
      stepRec(PI_OLD, 'Approved', 'Asha NoticeApproverOne', null),
      stepRec(PI_OLD, 'Approved', 'Ben NoticeApproverTwo', null)
    };
    Assert.areEqual(
      new List<String>{ 'rejected', 'pending', 'pending' },
      states(ctl(a.Id, 'REJECTED')),
      'Only the latest approval request counts'
    );
  }

  @IsTest
  static void noRejectedStepFallsBackToApprovalStatus() {
    Map<String, List<String>> expected = new Map<String, List<String>>{
      'Submitted For Approval' => new List<String>{
        'rejected',
        'pending',
        'pending'
      },
      SECONDARY => new List<String>{ 'ok', 'rejected', 'pending' },
      FINAL_LEVEL => new List<String>{ 'ok', 'ok', 'rejected' }
    };
    List<Account> accs = new List<Account>();
    List<String> keys = new List<String>(expected.keySet());
    for (String status : keys) {
      accs.add(account(true, true, true, status));
    }
    AccountOwnerApprovalNoticeController.mockSteps = new List<ProcessInstanceStep>();
    for (Integer i = 0; i < keys.size(); i++) {
      AccountOwnerApprovalNoticeController c = ctl(accs[i].Id, 'REJECTED');
      Assert.areEqual(
        expected.get(keys[i]),
        states(c),
        'Fallback from Approval Status ' + keys[i]
      );
      Assert.isFalse(c.getShowReason(), 'No reason without a step');
    }
  }

  // ------------------------------------------------------------------ account data

  @IsTest
  static void ownerFirstNameAndLastNameFallback() {
    Account a = fullAccount();
    Assert.areEqual(
      'Olive',
      ctl(a.Id, 'SUBMITTED').getOwnerName(),
      'First name used'
    );
    update new Account(Id = a.Id, OwnerId = user(OWNER_LAST).Id);
    Assert.areEqual(
      'NoticeLastOnly',
      ctl(a.Id, 'SUBMITTED').getOwnerName(),
      'Last name when no first name'
    );
  }

  @IsTest
  static void picklistsShownAsLabelsAndRecordTypeName() {
    seq++;
    Account a = new Account(
      Name = 'AON Labels ' + seq,
      Country__c = 'IN',
      RecordTypeId = rtId('Branch'),
      Line_of_Business__c = 'Cosmetic & Perfume (CP)',
      Category__c = 'CP01',
      Sub_Category__c = 'CPCP',
      Approval_Status__c = SECONDARY
    );
    insert a;
    Account shown = ctl(a.Id, 'SUBMITTED').getAccount();
    Assert.areEqual(
      label(Account.Line_of_Business__c, 'Cosmetic & Perfume (CP)'),
      shown.Line_of_Business__c,
      'LOB label'
    );
    Assert.areEqual(
      label(Account.Approval_Status__c, SECONDARY),
      shown.Approval_Status__c,
      'Approval status label'
    );
    Assert.areEqual(
      Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName()
        .get('Branch')
        .getName(),
      shown.RecordType.Name,
      'Record type name'
    );
  }

  @IsTest
  static void accountUrlPointsToLightningRecord() {
    Account a = fullAccount();
    String url = ctl(a.Id, 'SUBMITTED').getAccountUrl();
    Assert.isTrue(
      url.endsWith('/lightning/r/Account/' + a.Id + '/view'),
      'Account URL: ' + url
    );
  }

  // ------------------------------------------------------------------ templates

  private static Messaging.SingleEmailMessage render(
    String developerName,
    Id ownerId,
    Id accId
  ) {
    Id tplId = [
      SELECT Id
      FROM EmailTemplate
      WHERE DeveloperName = :developerName
      LIMIT 1
    ]
    .Id;
    return Messaging.renderStoredEmailTemplate(tplId, ownerId, accId);
  }

  private static void assertRendered(Id ownerId, Account a, String name) {
    // developer name, event, expected subject, expected badge text
    List<List<String>> cases = new List<List<String>>{
      new List<String>{
        'Account_Owner_Notice_Submitted',
        'Account ' + name + ' is under approval',
        'Under Approval'
      },
      new List<String>{
        'Account_Owner_Notice_Step_1_Approved',
        name + ': step 1 of 3 approved',
        'Step 1 of 3 approved'
      },
      new List<String>{
        'Account_Owner_Notice_Step_2_Approved',
        name + ': step 2 of 3 approved',
        'Step 2 of 3 approved'
      },
      new List<String>{
        'Account_Owner_Notice_Approved',
        'Account ' + name + ' is approved',
        'Approved'
      },
      new List<String>{
        'Account_Owner_Notice_Rejected',
        'Account ' + name + ' was rejected',
        'Rejected'
      }
    };
    for (List<String> c : cases) {
      Messaging.SingleEmailMessage m = render(c[0], ownerId, a.Id);
      Assert.areEqual(c[1], m.getSubject(), c[0] + ': subject');
      String html = m.getHtmlBody();
      Assert.isTrue(html.contains(name), c[0] + ': account title');
      Assert.isTrue(html.contains(c[2]), c[0] + ': badge ' + c[2]);
      Assert.isTrue(html.contains('View account'), c[0] + ': View account');
    }
  }

  @IsTest
  static void allFiveTemplatesRender() {
    Account a = fullAccount();
    Account row = [SELECT Name FROM Account WHERE Id = :a.Id];
    assertRendered(user(OWNER_FIRST).Id, a, row.Name);
  }

  @IsTest
  static void templatesRenderForSalesUserWithFieldAccessPermissionSet() {
    Account a = fullAccount();
    Account row = [SELECT Name FROM Account WHERE Id = :a.Id];
    User sales = user(OWNER_FIRST);
    System.runAs(sales) {
      assertRendered(sales.Id, a, row.Name);
    }
  }

  // ------------------------------------------------------------------ acc-58 re-approval

  private static final String ARROW =
    ' ' +
    String.fromCharArray(new List<Integer>{ 8594 }) +
    ' ';
  private static final String RE_SUMMARY =
    'Sales Area 1100/01/00: Incoterms CIF' + ARROW + 'CFR';

  /** SAP-coded account with a change summary, i.e. an acc-58 re-approval. */
  private static Account reapprovalAccount(String summary, String sapCode) {
    seq++;
    Account a = new Account(
      Name = 'AON Re ' + seq,
      Country__c = 'IN',
      RecordTypeId = rtId('Branch'),
      OwnerId = user(OWNER_FIRST).Id,
      Approval_Status__c = 'Submitted For Approval',
      Approver_1__c = user(APPR1).Id,
      Approver_2__c = user(APPR2).Id,
      Approver_3__c = user(APPR3).Id,
      Approval_Change_Summary__c = summary,
      AccountNumber = sapCode == null ? null : sapCode + String.valueOf(1000 + seq)
    );
    insert a;
    return a;
  }

  @IsTest
  static void reapprovalNeedsBothSapCodeAndSummary() {
    Assert.isTrue(
      ctl(reapprovalAccount(RE_SUMMARY, '58').Id, 'SUBMITTED').getIsReapproval(),
      'SAP code + summary'
    );
    Assert.isFalse(
      ctl(reapprovalAccount(RE_SUMMARY, null).Id, 'SUBMITTED').getIsReapproval(),
      'prospect with a summary is a new-account approval'
    );
    AccountOwnerApprovalNoticeController noSummary = ctl(
      reapprovalAccount(null, '58').Id,
      'SUBMITTED'
    );
    Assert.isFalse(noSummary.getIsReapproval(), 'SAP code without summary');
    Assert.isTrue(noSummary.getChangeRows().isEmpty(), 'no change rows');
    Assert.isNull(noSummary.getChangedBy(), 'no changed-by');
    Assert.areEqual('Under Approval', noSummary.getBadgeText(), 'normal badge');
  }

  @IsTest
  static void reapprovalShowsChangeRowsAndChangeWording() {
    Account a = reapprovalAccount(RE_SUMMARY, '58');
    AccountOwnerApprovalNoticeController c = ctl(a.Id, 'SUBMITTED');
    Assert.areEqual('Under Re-approval', c.getBadgeText(), 'badge');
    Assert.isTrue(c.getMessage().contains('sent for re-approval'), c.getMessage());
    List<AccountApprovalEmailController.ChangeRow> rows = c.getChangeRows();
    Assert.areEqual(1, rows.size(), 'one change row');
    Assert.areEqual('Incoterms', rows[0].field, 'field');
    Assert.areEqual('Sales Area 1100/01/00', rows[0].location, 'where');
    Assert.isNotNull(c.getChangedBy(), 'changed-by from LastModifiedBy');

    Assert.areEqual(
      'Asha NoticeApproverOne approved your change. It is now with Ben NoticeApproverTwo.',
      ctl(a.Id, 'STEP1').getMessage(),
      'step 1 wording'
    );
    AccountOwnerApprovalNoticeController approved = ctl(a.Id, 'APPROVED');
    Assert.areEqual('Approved', approved.getBadgeText(), 'approved badge kept');
    Assert.areEqual(
      'Next: the approved change can now be sent to SAP.',
      approved.getNextText(),
      'next text'
    );
    AccountOwnerApprovalNoticeController.mockSteps = new List<ProcessInstanceStep>{
      stepRec(PI_NEW, 'Rejected', 'Asha NoticeApproverOne', null)
    };
    AccountOwnerApprovalNoticeController rejected = ctl(a.Id, 'REJECTED');
    Assert.areEqual(
      'Asha NoticeApproverOne rejected your change.',
      rejected.getMessage(),
      'rejected wording'
    );
    Assert.isTrue(
      rejected.getResubmitText().startsWith('The change was not approved'),
      'resubmit text'
    );
  }

  @IsTest
  static void newAccountKeepsAccountWording() {
    Account a = fullAccount();
    AccountOwnerApprovalNoticeController c = ctl(a.Id, 'APPROVED');
    Assert.areEqual(
      'Next: the account moves to Activation Pending and can be synced to SAP.',
      c.getNextText(),
      'next text'
    );
    Assert.areEqual(
      'Update the account and submit it for approval again.',
      c.getResubmitText(),
      'resubmit text'
    );
  }

  @IsTest
  static void renderedReapprovalTemplatesShowWhatChangedAndStatus() {
    Account a = reapprovalAccount(RE_SUMMARY, '58');
    Account row = [
      SELECT Name, AccountNumber, toLabel(Approval_Status__c)
      FROM Account
      WHERE Id = :a.Id
    ];
    Id ownerId = user(OWNER_FIRST).Id;
    Messaging.SingleEmailMessage m = render(
      'Account_Owner_Notice_Submitted',
      ownerId,
      a.Id
    );
    Assert.areEqual(
      'Account ' + row.Name + ' is under re-approval',
      m.getSubject(),
      'subject'
    );
    for (String dev : new List<String>{
      'Account_Owner_Notice_Submitted',
      'Account_Owner_Notice_Step_1_Approved',
      'Account_Owner_Notice_Step_2_Approved',
      'Account_Owner_Notice_Approved',
      'Account_Owner_Notice_Rejected'
    }) {
      String html = render(dev, ownerId, a.Id).getHtmlBody();
      Assert.isTrue(html.contains('What changed'), dev + ': change table');
      Assert.isTrue(html.contains('Incoterms'), dev + ': change row');
      Assert.isTrue(html.contains(row.AccountNumber), dev + ': SAP customer');
      Assert.isTrue(html.contains('Approval status'), dev + ': status row');
      Assert.isTrue(
        html.contains(row.Approval_Status__c),
        dev + ': status value'
      );
      Assert.isFalse(html.contains('Line of Business'), dev + ': no LOB row');
    }
    String plain = render('Account_Owner_Notice_Submitted', ownerId, a.Id)
      .getPlainTextBody();
    Assert.isTrue(plain.contains('re-approval'), 'plain text: ' + plain);
  }

  @IsTest
  static void renderedRejectionTemplateShowsReasonFromMock() {
    Account a = fullAccount();
    AccountOwnerApprovalNoticeController.mockSteps = new List<ProcessInstanceStep>{
      stepRec(PI_NEW, 'Rejected', 'Asha NoticeApproverOne', 'Missing GST')
    };
    String html = render('Account_Owner_Notice_Rejected', user(OWNER_FIRST).Id, a.Id)
      .getHtmlBody();
    Assert.isTrue(html.contains('Reason: Missing GST'), 'Reason box rendered');
    Assert.isTrue(
      html.contains('Asha NoticeApproverOne rejected your account.'),
      'Rejector rendered'
    );
  }
}