/**
 * Account UFRS-22: SalesRecommendationNoticeController, the data behind the Sales_Recommendation_Finance email
 * (SalesRecommendationNotice component): recommendation rows, account block, approval comments and the attached / skipped
 * file lists. Approval comments come from ProcessInstanceStep, which cannot be inserted in a test: they are fed through the
 * mockSteps seam, plus two tests that drive the real approval engine (the submit comment written by the Account_Approval
 * flow and an approver's comment).
 */
@IsTest
private class SalesRecommendationNoticeControllerTest {
  private static final String OWNER = 'srnc.owner@acc22ctl.invalid';
  private static final String APPR1 = 'srnc.appr1@acc22ctl.invalid';
  private static final String APPR2 = 'srnc.appr2@acc22ctl.invalid';
  private static final String APPR3 = 'srnc.appr3@acc22ctl.invalid';
  private static final String SALES = 'srnc.sales@acc22ctl.invalid';
  private static final String NO_ACCESS = 'srnc.noacc@acc22ctl.invalid';
  private static final String FULL = 'SRNC Full Account';
  private static final String EMPTY = 'SRNC Empty Account';
  private static final String CSR_NAME = 'Rekha Patel';
  private static final String SUBMITTED = 'Submitted For Approval';
  private static final String PI_LATEST = '04g000000000002AAA';
  private static final String PI_EARLIER = '04g000000000001AAA';

  private static Integer seq = 0;

  @TestSetup
  static void setup() {
    System.runAs(new User(Id = UserInfo.getUserId())) {
      Id admin = profileId('System Administrator');
      insert new List<User>{
        newUser(admin, OWNER, 'srncow', 'Olivia', 'SrncOwner'),
        newUser(admin, APPR1, 'srncap1', 'Asha', 'SrncApprOne'),
        newUser(admin, APPR2, 'srncap2', 'Bela', 'SrncApprTwo'),
        newUser(admin, APPR3, 'srncap3', 'Cara', 'SrncApprThree'),
        newUser(profileId('PGP Minimum Access Profile'), SALES, 'srncsal', 'Sam', 'SrncSales'),
        newUser(profileId('Minimum Access - Salesforce'), NO_ACCESS, 'srncnoa', 'Nora', 'SrncNoAccess')
      };
      insert new PermissionSetAssignment(
        AssigneeId = userId(SALES),
        PermissionSetId = [SELECT Id FROM PermissionSet WHERE Name = 'Account_Field_Access' LIMIT 1].Id
      );
    }
    Account full = new Account(
      Name = FULL,
      RecordTypeId = rtId('Branch'),
      Country__c = 'US',
      Partner_Function_Grouping__c = 'BP01',
      OwnerId = userId(OWNER),
      Line_of_Business__c = 'Cosmetic & Perfume (CP)',
      Category__c = 'CP01',
      Sub_Category__c = 'CPCP',
      CSR__c = CSR_NAME,
      Annual_Sales_Value__c = 2500000,
      Line_of_Credit_Requested__c = 75000.5
    );
    Account empty = new Account(
      Name = EMPTY,
      RecordTypeId = rtId('Branch'),
      Country__c = 'US',
      Partner_Function_Grouping__c = 'BP01'
    );
    insert new List<Account>{ full, empty };
  }

  // ------------------------------------------------------------------ helpers

  private static Id profileId(String name) {
    return [SELECT Id FROM Profile WHERE Name = :name LIMIT 1].Id;
  }

  private static Id userId(String username) {
    return [SELECT Id FROM User WHERE Username = :username LIMIT 1].Id;
  }

  private static String userName(String username) {
    return [SELECT Name FROM User WHERE Username = :username LIMIT 1].Name;
  }

  private static Id rtId(String devName) {
    return Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get(devName).getRecordTypeId();
  }

  private static User newUser(Id profId, String username, String alias, String first, String last) {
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

  private static Account byName(String name) {
    return [SELECT Id, Name, CurrencyIsoCode FROM Account WHERE Name = :name LIMIT 1];
  }

  /** Controller as the notifier's sendEmail sees it: the render guard is open. */
  private static SalesRecommendationNoticeController ctl(Id accId) {
    SalesRecommendationNoticeController.renderAllowed = true;
    SalesRecommendationNoticeController c = new SalesRecommendationNoticeController();
    c.accountId = accId;
    return c;
  }

  private static String label(Schema.SObjectField f, String value) {
    for (Schema.PicklistEntry e : f.getDescribe().getPicklistValues()) {
      if (e.getValue() == value) {
        return e.getLabel();
      }
    }
    return value;
  }

  private static String val(List<SalesRecommendationNoticeController.Row> rows, String rowLabel) {
    for (SalesRecommendationNoticeController.Row r : rows) {
      if (r.label == rowLabel) {
        return r.value;
      }
    }
    return 'ROW NOT FOUND: ' + rowLabel;
  }

  private static List<String> labels(List<SalesRecommendationNoticeController.Row> rows) {
    List<String> out = new List<String>();
    for (SalesRecommendationNoticeController.Row r : rows) {
      out.add(r.label);
    }
    return out;
  }

  private static Sales_Area__c area(Id accId, String org, String channel, String division, String payment, String inco, String location) {
    return new Sales_Area__c(
      Account__c = accId,
      Sales_Org__c = org,
      Distribution_Channel__c = channel,
      Division__c = division,
      Payment_Terms__c = payment,
      Inco_Terms__c = inco,
      Incoterm_Location__c = location
    );
  }

  /** "Sales Area <org> / <channel> / <division>" with the picklist labels, as the email shows it. */
  private static String areaLabel(String org, String channel, String division) {
    return 'Sales Area ' +
      label(Sales_Area__c.Sales_Org__c, org) +
      ' / ' +
      label(Sales_Area__c.Distribution_Channel__c, channel) +
      ' / ' +
      label(Sales_Area__c.Division__c, division);
  }

  private static ContentVersion file(String title, String docType, Id parentId) {
    return fileOfSize(title, docType, parentId, 1);
  }

  /** A file of exactly `bytes` bytes (ContentSize). */
  private static ContentVersion fileOfSize(String title, String docType, Id parentId, Integer bytes) {
    return new ContentVersion(
      Title = title,
      PathOnClient = title + '.pdf',
      VersionData = Blob.valueOf('x'.repeat(bytes)),
      ContentVersion__c = docType,
      FirstPublishLocationId = parentId
    );
  }

  /** In-memory ProcessInstanceStep (the object cannot be inserted); actor null = no Actor loaded. */
  private static ProcessInstanceStep step(String instanceId, String status, String comments, String actorName) {
    Map<String, Object> m = new Map<String, Object>{
      'attributes' => new Map<String, Object>{ 'type' => 'ProcessInstanceStep' },
      'ProcessInstanceId' => instanceId,
      'StepStatus' => status,
      'Comments' => comments
    };
    if (actorName != null) {
      m.put(
        'Actor',
        new Map<String, Object>{ 'attributes' => new Map<String, Object>{ 'type' => 'User' }, 'Name' => actorName }
      );
    }
    return (ProcessInstanceStep) JSON.deserialize(JSON.serialize(m), ProcessInstanceStep.class);
  }

  private static void assertSingleDash(List<SalesRecommendationNoticeController.Row> rows, String what) {
    Assert.areEqual(1, rows.size(), what + ': one row');
    Assert.areEqual('-', rows[0].label, what + ': dash label');
    Assert.areEqual('-', rows[0].value, what + ': dash value');
  }

  // ------------------------------------------------------------------ AC5: recommendation rows

  // AC5: sales value ("USD #,##0"), credit limit recommended, then Payment Terms per active Sales Area and per Company Code
  @IsTest
  static void recommendationRowsShowSalesValueCreditLimitAndPaymentTerms() {
    Account full = byName(FULL);
    insert new List<Sales_Area__c>{
      area(full.Id, '1100', '01', '00', '0001', 'CIF', 'Pune'),
      area(full.Id, '1100', '02', 'CP', '0002', null, 'Delhi'),
      new Sales_Area__c(
        Account__c = full.Id,
        Sales_Org__c = '2100',
        Distribution_Channel__c = '01',
        Division__c = '00',
        Payment_Terms__c = '0003',
        Inco_Terms__c = 'CFR',
        Incoterm_Location__c = 'Goa',
        Deactive__c = true
      )
    };
    insert new List<Company_Code_Detail__c>{
      new Company_Code_Detail__c(Account__c = full.Id, Company_Code__c = '1100', Payment_Terms__c = '0002'),
      new Company_Code_Detail__c(Account__c = full.Id, Company_Code__c = '2100')
    };
    String first = areaLabel('1100', '01', '00') + ' - Payment Terms';
    String second = areaLabel('1100', '02', 'CP') + ' - Payment Terms';
    String codeOne = 'Company Code ' + label(Company_Code_Detail__c.Company_Code__c, '1100') + ' - Payment Terms';
    String codeTwo = 'Company Code ' + label(Company_Code_Detail__c.Company_Code__c, '2100') + ' - Payment Terms';

    List<SalesRecommendationNoticeController.Row> rows = ctl(full.Id).getRecommendationRows();

    Assert.areEqual(
      new List<String>{ 'Estimated Annual Sales Value', 'Credit Limit Recommended', first, second, codeOne, codeTwo },
      labels(rows),
      'AC5: rows in order, the deactivated Sales Area left out'
    );
    Assert.areEqual('USD 2,500,000', rows[0].value, 'AC5: annual sales value');
    Assert.areEqual(full.CurrencyIsoCode + ' 75,000.50', rows[1].value, 'AC5: credit limit recommended, account currency, 2 decimals');
    Assert.areEqual(label(Sales_Area__c.Payment_Terms__c, '0001'), rows[2].value, 'first Sales Area payment terms by label');
    Assert.areEqual(label(Sales_Area__c.Payment_Terms__c, '0002'), rows[3].value, 'second Sales Area payment terms by label');
    Assert.areEqual(label(Company_Code_Detail__c.Payment_Terms__c, '0002'), rows[4].value, 'Company Code payment terms by label');
    Assert.areEqual('-', rows[5].value, 'AC5: blank Company Code terms show a dash');
  }

  // AC5: nothing filled -> the two fixed rows show "-", no payment term rows
  @IsTest
  static void recommendationRowsShowDashesWhenNothingIsFilled() {
    List<SalesRecommendationNoticeController.Row> rows = ctl(byName(EMPTY).Id).getRecommendationRows();

    Assert.areEqual(new List<String>{ 'Estimated Annual Sales Value', 'Credit Limit Recommended' }, labels(rows), 'AC5: fixed rows only');
    Assert.areEqual('-', rows[0].value, 'AC5: blank sales value');
    Assert.areEqual('-', rows[1].value, 'AC5: blank credit limit');
  }

  // ------------------------------------------------------------------ AC5: account block

  // AC5: labels (not API values) and names
  @IsTest
  static void accountRowsShowLabelsAndNames() {
    List<SalesRecommendationNoticeController.Row> rows = ctl(byName(FULL).Id).getAccountRows();

    Assert.areEqual(
      new List<String>{ 'Account Name', 'Customer Type', 'Account Owner', 'CSR', 'Country', 'Line of Business', 'SAP Customer Number' },
      labels(rows),
      'AC5: account rows in order'
    );
    Assert.areEqual(FULL, val(rows, 'Account Name'), 'name');
    Assert.areEqual(label(Account.Partner_Function_Grouping__c, 'BP01'), val(rows, 'Customer Type'), 'grouping by label');
    Assert.areEqual('Olivia SrncOwner', val(rows, 'Account Owner'), 'owner name');
    Assert.areEqual(label(Account.CSR__c, CSR_NAME), val(rows, 'CSR'), 'CSR');
    Assert.areEqual(label(Account.Country__c, 'US'), val(rows, 'Country'), 'country by label, not the ISO code');
    Assert.areEqual(label(Account.Line_of_Business__c, 'Cosmetic & Perfume (CP)'), val(rows, 'Line of Business'), 'LoB by label');
    Assert.areEqual('-', val(rows, 'SAP Customer Number'), 'AC5: no SAP number yet shows a dash');
  }

  // AC5: blank values show "-"
  @IsTest
  static void accountRowsShowDashForBlankValues() {
    List<SalesRecommendationNoticeController.Row> rows = ctl(byName(EMPTY).Id).getAccountRows();

    Assert.areEqual(EMPTY, val(rows, 'Account Name'), 'name');
    Assert.areEqual('-', val(rows, 'CSR'), 'AC5: blank CSR');
    Assert.areEqual('-', val(rows, 'Line of Business'), 'AC5: blank line of business');
    Assert.areEqual('-', val(rows, 'SAP Customer Number'), 'AC5: blank SAP number');
  }

  @IsTest
  static void sapNumberIsShownWhenFilled() {
    Account a = new Account(
      Name = 'SRNC Coded ' + (seq++),
      RecordTypeId = rtId('Branch'),
      Country__c = 'US',
      AccountNumber = '7012345'
    );
    insert a;

    Assert.areEqual('7012345', val(ctl(a.Id).getAccountRows(), 'SAP Customer Number'), 'SAP number shown');
  }

  // ------------------------------------------------------------------ AC5: approval comments (mockSteps)

  // AC5: newest-first query result is shown oldest first: the sales rep's submit comment, then each approver step
  @IsTest
  static void commentRowsListSalesRepThenApproversInOrder() {
    SalesRecommendationNoticeController.mockSteps = new List<ProcessInstanceStep>{
      step(PI_LATEST, 'Approved', 'Level two fine', 'Bela Approver'),
      step(PI_LATEST, 'Approved', 'Level one fine', 'Asha Approver'),
      step(PI_LATEST, 'Started', 'Please recommend 30 days', 'Sam Sales')
    };

    List<SalesRecommendationNoticeController.Row> rows = ctl(byName(FULL).Id).getCommentRows();

    Assert.areEqual(
      new List<String>{ 'Sales rep (Sam Sales)', 'Asha Approver (Approved - step 1)', 'Bela Approver (Approved - step 2)' },
      labels(rows),
      'AC5: labels and order'
    );
    Assert.areEqual('Please recommend 30 days', rows[0].value, 'AC5: submit comment');
    Assert.areEqual('Level one fine', rows[1].value, 'AC5: approver 1 comment');
    Assert.areEqual('Level two fine', rows[2].value, 'AC5: approver 2 comment');
  }

  // AC5: steps without a comment are skipped but still count as a step number
  @IsTest
  static void commentRowsSkipBlankCommentsButKeepStepNumbers() {
    SalesRecommendationNoticeController.mockSteps = new List<ProcessInstanceStep>{
      step(PI_LATEST, 'Approved', 'Final ok', 'Cara Approver'),
      step(PI_LATEST, 'Approved', '   ', 'Bela Approver'),
      step(PI_LATEST, 'Approved', null, 'Asha Approver'),
      step(PI_LATEST, 'Started', '', 'Sam Sales')
    };

    List<SalesRecommendationNoticeController.Row> rows = ctl(byName(FULL).Id).getCommentRows();

    Assert.areEqual(1, rows.size(), 'AC5: only the step with a comment');
    Assert.areEqual('Cara Approver (Approved - step 3)', rows[0].label, 'AC5: blank steps still counted');
    Assert.areEqual('Final ok', rows[0].value, 'comment');
  }

  // AC5: only the latest approval request is shown (an earlier rejected request is history)
  @IsTest
  static void commentRowsShowOnlyTheLatestRequest() {
    SalesRecommendationNoticeController.mockSteps = new List<ProcessInstanceStep>{
      step(PI_LATEST, 'Approved', 'Second time ok', 'Asha Approver'),
      step(PI_LATEST, 'Started', 'Resubmitted with fixes', 'Sam Sales'),
      step(PI_EARLIER, 'Rejected', 'Missing documents', 'Asha Approver'),
      step(PI_EARLIER, 'Started', 'First submit', 'Sam Sales')
    };

    List<SalesRecommendationNoticeController.Row> rows = ctl(byName(FULL).Id).getCommentRows();

    Assert.areEqual(
      new List<String>{ 'Sales rep (Sam Sales)', 'Asha Approver (Approved - step 1)' },
      labels(rows),
      'AC5: the earlier request is left out'
    );
    Assert.areEqual('Resubmitted with fixes', rows[0].value, 'latest submit comment');
  }

  // AC5: a rejection is a decision step too; other statuses show the status only; no actor shows "-"
  @IsTest
  static void commentRowsLabelRejectionsOtherStatusesAndMissingActor() {
    SalesRecommendationNoticeController.mockSteps = new List<ProcessInstanceStep>{
      step(PI_LATEST, 'Rejected', 'Not acceptable', 'Cara Approver'),
      step(PI_LATEST, 'Reassigned', 'Passing on', 'Asha Approver'),
      step(PI_LATEST, 'Started', 'Please approve', null)
    };

    List<SalesRecommendationNoticeController.Row> rows = ctl(byName(FULL).Id).getCommentRows();

    Assert.areEqual(
      new List<String>{ 'Sales rep (-)', 'Asha Approver (Reassigned)', 'Cara Approver (Rejected - step 1)' },
      labels(rows),
      'AC5: labels'
    );
  }

  // AC5: no steps at all -> one "-" row (mock and real query)
  @IsTest
  static void commentRowsShowDashWhenThereAreNoSteps() {
    SalesRecommendationNoticeController.mockSteps = new List<ProcessInstanceStep>();
    assertSingleDash(ctl(byName(FULL).Id).getCommentRows(), 'AC5: empty mock');

    SalesRecommendationNoticeController.mockSteps = null;
    assertSingleDash(ctl(byName(FULL).Id).getCommentRows(), 'AC5: account never submitted (real query)');
  }

  // AC5: steps exist but none has a comment -> "-"
  @IsTest
  static void commentRowsShowDashWhenNoStepHasAComment() {
    SalesRecommendationNoticeController.mockSteps = new List<ProcessInstanceStep>{
      step(PI_LATEST, 'Approved', null, 'Asha Approver'),
      step(PI_LATEST, 'Started', null, 'Sam Sales')
    };

    assertSingleDash(ctl(byName(FULL).Id).getCommentRows(), 'AC5: no comments');
  }

  // ------------------------------------------------------------------ AC5: missing / unknown account never throws

  @IsTest
  static void nullAccountIdShowsDashesAndNeverThrows() {
    SalesRecommendationNoticeController c = ctl(null);

    Assert.areEqual('-', c.getAccountName(), 'name');
    Assert.isNull(c.getAccountUrl(), 'no link without an account');
    assertSingleDash(c.getRecommendationRows(), 'recommendation');
    assertSingleDash(c.getAccountRows(), 'account block');
    assertSingleDash(c.getCommentRows(), 'comments');
    Assert.isTrue(c.getAttachedFiles().isEmpty(), 'no attached files');
    Assert.isTrue(c.getSkippedFiles().isEmpty(), 'no skipped files');
    Assert.isFalse(c.getHasAttachedFiles(), 'has attached');
    Assert.isFalse(c.getHasSkippedFiles(), 'has skipped');
  }

  @IsTest
  static void unknownAndForeignIdsShowDashesAndNeverThrow() {
    for (Id target : new List<Id>{ Id.valueOf('001000000000001AAA'), UserInfo.getUserId() }) {
      SalesRecommendationNoticeController c = ctl(target);
      Assert.areEqual('-', c.getAccountName(), 'name for ' + target);
      assertSingleDash(c.getRecommendationRows(), 'recommendation for ' + target);
      assertSingleDash(c.getAccountRows(), 'account block for ' + target);
      assertSingleDash(c.getCommentRows(), 'comments for ' + target);
      Assert.isFalse(c.getHasAttachedFiles(), 'no files for ' + target);
    }
  }

  @IsTest
  static void accountUrlOpensTheLightningRecordPage() {
    Account full = byName(FULL);

    Assert.isTrue(ctl(full.Id).getAccountUrl().endsWith('/lightning/r/Account/' + full.Id + '/view'), 'link to the account');
  }

  // ------------------------------------------------------------------ AC6: files

  // AC6: the lists are exactly what selectAttachments gives (the email attaches the same files); types Finance does not get
  // (Customer AQL, Other, untyped) are in neither list
  @IsTest
  static void fileListsMatchWhatIsAttached() {
    Account full = byName(FULL);
    insert file('First Spec', 'Credit Application', full.Id);
    insert new List<ContentVersion>{
      file('Second Spec', 'W-9', full.Id),
      file('AQL Report', 'Customer AQL', full.Id),
      file('Misc', 'Other', full.Id),
      file('Untyped', null, full.Id)
    };
    SalesRecommendationNotifier.Selection s = SalesRecommendationNotifier.selectAttachments(full.Id);

    SalesRecommendationNoticeController c = ctl(full.Id);

    Assert.areEqual(s.attachedNames, c.getAttachedFiles(), 'AC6: attached list equals the selection');
    Assert.areEqual(s.skippedNames, c.getSkippedFiles(), 'AC6: skipped list equals the selection');
    Assert.areEqual(2, c.getAttachedFiles().size(), 'two files attached, the other types are ignored');
    Assert.areEqual('Second Spec.pdf', c.getAttachedFiles()[0], 'AC6: newest first');
    Assert.isTrue(c.getHasAttachedFiles(), 'has attached');
    Assert.isFalse(c.getHasSkippedFiles(), 'nothing skipped');
  }

  // AC6: no files -> no sections
  @IsTest
  static void noFilesMeansNoFileSections() {
    SalesRecommendationNoticeController c = ctl(byName(EMPTY).Id);

    Assert.isFalse(c.getHasAttachedFiles(), 'no attached section');
    Assert.isFalse(c.getHasSkippedFiles(), 'no skipped section');
  }

  // AC6: more files than MAX_FILES -> the newest are attached, the older ones listed as not attached; lists match the selection
  @IsTest
  static void filesOverTheCountLimitAreListedAsSkipped() {
    Account full = byName(FULL);
    insert file('Old', 'W-9', full.Id);
    insert file('Middle', 'W-9', full.Id);
    insert file('New', 'W-9', full.Id);
    SalesRecommendationNotifier.MAX_FILES = 2;
    SalesRecommendationNotifier.Selection s = SalesRecommendationNotifier.selectAttachments(full.Id);

    SalesRecommendationNoticeController c = ctl(full.Id);

    Assert.areEqual(new List<String>{ 'New.pdf', 'Middle.pdf' }, c.getAttachedFiles(), 'AC6: attached up to the limit');
    Assert.areEqual(new List<String>{ 'Old.pdf' }, c.getSkippedFiles(), 'AC6: the rest is listed as not attached');
    Assert.areEqual(s.attachedNames, c.getAttachedFiles(), 'attached list equals the selection');
    Assert.areEqual(s.skippedNames, c.getSkippedFiles(), 'skipped list equals the selection');
    Assert.isTrue(c.getHasAttachedFiles(), 'attached section shown');
    Assert.isTrue(c.getHasSkippedFiles(), 'skipped section shown');
  }

  // AC6: a file over the byte budget is listed as not attached while a smaller, older one is still attached
  @IsTest
  static void fileOverTheByteBudgetIsListedAsSkipped() {
    Account full = byName(FULL);
    insert fileOfSize('Tiny', 'W-9', full.Id, 2);
    insert fileOfSize('Big', 'ST-3', full.Id, 10);
    SalesRecommendationNotifier.MAX_BYTES = 8;
    SalesRecommendationNotifier.Selection s = SalesRecommendationNotifier.selectAttachments(full.Id);

    SalesRecommendationNoticeController c = ctl(full.Id);

    Assert.areEqual(new List<String>{ 'Tiny.pdf' }, c.getAttachedFiles(), 'AC6: the small file is attached');
    Assert.areEqual(new List<String>{ 'Big.pdf' }, c.getSkippedFiles(), 'AC6: the 10 byte file does not fit and is listed');
    Assert.areEqual(s.attachedNames, c.getAttachedFiles(), 'attached list equals the selection');
    Assert.areEqual(s.skippedNames, c.getSkippedFiles(), 'skipped list equals the selection');
  }

  // ------------------------------------------------------------------ attachments failed (retry without attachments)

  // retry without attachments: nothing is "attached", everything (attached + skipped) is listed as to open in Salesforce
  @IsTest
  static void whenAttachmentsFailedEveryFileIsListedAsNotAttached() {
    Account full = byName(FULL);
    insert file('Old', 'W-9', full.Id);
    insert file('Middle', 'W-9', full.Id);
    insert file('New', 'W-9', full.Id);
    SalesRecommendationNotifier.MAX_FILES = 2;
    SalesRecommendationNoticeController c = ctl(full.Id);
    SalesRecommendationNoticeController.attachmentsFailedIds = new Set<Id>{ full.Id };

    Assert.isTrue(c.getAttachmentsFailed(), 'the failed state is on');
    Assert.isTrue(c.getAttachedFiles().isEmpty(), 'nothing is attached on the retry');
    Assert.isFalse(c.getHasAttachedFiles(), 'no attached section');
    Assert.areEqual(new List<String>{ 'New.pdf', 'Middle.pdf', 'Old.pdf' }, c.getSkippedFiles(), 'attached + skipped names are listed');
    Assert.isTrue(c.getHasSkippedFiles(), 'skipped section shown');
  }

  // the failed state is per account, and only while the render guard is open
  @IsTest
  static void attachmentsFailedOnlyAppliesToTheAccountsInTheRetrySet() {
    Account full = byName(FULL);
    Account empty = byName(EMPTY);
    insert file('Spec', 'W-9', full.Id);
    SalesRecommendationNoticeController.attachmentsFailedIds = new Set<Id>{ empty.Id };

    SalesRecommendationNoticeController c = ctl(full.Id);

    Assert.isFalse(c.getAttachmentsFailed(), 'an account that is not in the retry set');
    Assert.areEqual(new List<String>{ 'Spec.pdf' }, c.getAttachedFiles(), 'its files are attached as usual');
    Assert.isTrue(c.getSkippedFiles().isEmpty(), 'nothing skipped');

    SalesRecommendationNoticeController.renderAllowed = false;
    SalesRecommendationNoticeController.attachmentsFailedIds = new Set<Id>{ full.Id };
    Assert.isFalse(c.getAttachmentsFailed(), 'never true while the render guard is closed');

    SalesRecommendationNoticeController.renderAllowed = true;
    Assert.isFalse(ctl(null).getAttachmentsFailed(), 'never true without an account');
  }

  // ------------------------------------------------------------------ render guard

  // the guard is closed by default and closed again after the notifier's sendEmail: no data in any getter
  @IsTest
  static void withTheRenderGuardClosedEveryGetterShowsNothing() {
    Account full = byName(FULL);
    insert file('Spec', 'W-9', full.Id);
    SalesRecommendationNoticeController.mockSteps = new List<ProcessInstanceStep>{
      step(PI_LATEST, 'Started', 'A comment that must not leak', 'Sam Sales')
    };
    SalesRecommendationNoticeController.attachmentsFailedIds = new Set<Id>{ full.Id };
    SalesRecommendationNoticeController c = new SalesRecommendationNoticeController();
    c.accountId = full.Id;

    Assert.isFalse(SalesRecommendationNoticeController.renderAllowed, 'the guard is closed by default');
    Assert.areEqual('-', c.getAccountName(), 'account name');
    Assert.isNull(c.getAccountUrl(), 'account link');
    assertSingleDash(c.getRecommendationRows(), 'recommendation');
    assertSingleDash(c.getAccountRows(), 'account block');
    assertSingleDash(c.getCommentRows(), 'comments');
    Assert.isTrue(c.getAttachedFiles().isEmpty(), 'attached files');
    Assert.isTrue(c.getSkippedFiles().isEmpty(), 'skipped files');
    Assert.isFalse(c.getHasAttachedFiles(), 'has attached');
    Assert.isFalse(c.getHasSkippedFiles(), 'has skipped');
    Assert.isFalse(c.getAttachmentsFailed(), 'attachments failed');
  }

  // ------------------------------------------------------------------ users without access

  // the email is rendered as whoever finished the approval: a sales user and a user with no Account access see the same data
  @IsTest
  static void rendersTheSameForSalesAndNoAccessUsers() {
    Id fullId = byName(FULL).Id;
    for (String username : new List<String>{ SALES, NO_ACCESS }) {
      System.runAs(new User(Id = userId(username))) {
        SalesRecommendationNoticeController c = ctl(fullId);
        Assert.areEqual(FULL, c.getAccountName(), username + ': name');
        Assert.areEqual('USD 2,500,000', val(c.getRecommendationRows(), 'Estimated Annual Sales Value'), username + ': sales value');
        Assert.areEqual('Olivia SrncOwner', val(c.getAccountRows(), 'Account Owner'), username + ': owner');
        assertSingleDash(c.getCommentRows(), username + ': comments');
        Assert.isFalse(c.getHasAttachedFiles(), username + ': files query works');
      }
    }
  }

  // ------------------------------------------------------------------ real approval engine

  private static Account insertSubmittable(String comments) {
    seq++;
    Account a = new Account(
      Name = 'SRNC Engine ' + seq,
      RecordTypeId = rtId('Branch'),
      Country__c = 'IN',
      Accout_Status__c = 'Prospect',
      Additional_Comments__c = comments,
      Approver_1__c = userId(APPR1),
      Approver_2__c = userId(APPR2),
      Approver_3__c = userId(APPR3)
    );
    insert a;
    return a;
  }

  private static String startedComment(Id accId) {
    return [
      SELECT Comments
      FROM ProcessInstanceStep
      WHERE ProcessInstance.TargetObjectId = :accId AND StepStatus = 'Started'
      LIMIT 1
    ]
    .Comments;
  }

  // Account_Approval submit: the sales rep's Additional Comments become the submit comment, shown as the "Sales rep" row,
  // followed by the approver's own comment
  @IsTest
  static void submitCommentAndApproverCommentShowInTheEmailRows() {
    Account acc = insertSubmittable('Needs credit review before the first order');

    Test.startTest();
    update new Account(Id = acc.Id, Approval_Status__c = SUBMITTED);
    Assert.areEqual(
      'Needs credit review before the first order',
      startedComment(acc.Id),
      'the submit comment is Additional_Comments__c'
    );
    ProcessInstanceWorkitem item = [
      SELECT Id
      FROM ProcessInstanceWorkitem
      WHERE ProcessInstance.TargetObjectId = :acc.Id
    ];
    System.runAs(new User(Id = userId(APPR1))) {
      Approval.ProcessWorkitemRequest req = new Approval.ProcessWorkitemRequest();
      req.setWorkitemId(item.Id);
      req.setAction('Approve');
      req.setComments('Approver one agrees');
      Assert.isTrue(Approval.process(req).isSuccess(), 'approved');
    }
    List<SalesRecommendationNoticeController.Row> rows = ctl(acc.Id).getCommentRows();
    Test.stopTest();

    Assert.areEqual(2, rows.size(), 'AC5: submit comment and approver comment: ' + labels(rows));
    Assert.isTrue(rows[0].label.startsWith('Sales rep ('), 'AC5: first row is the sales rep: ' + rows[0].label);
    Assert.areEqual('Needs credit review before the first order', rows[0].value, 'AC5: submit comment in the row');
    Assert.areEqual(userName(APPR1) + ' (Approved - step 1)', rows[1].label, 'AC5: approver row label');
    Assert.areEqual('Approver one agrees', rows[1].value, 'AC5: approver comment');
  }

  // no Additional Comments -> no submit comment, so no "Sales rep" row
  @IsTest
  static void submitWithoutAdditionalCommentsLeavesNoSalesRepRow() {
    Account acc = insertSubmittable(null);

    Test.startTest();
    update new Account(Id = acc.Id, Approval_Status__c = SUBMITTED);
    Test.stopTest();

    Assert.isTrue(String.isBlank(startedComment(acc.Id)), 'no submit comment');
    assertSingleDash(ctl(acc.Id).getCommentRows(), 'AC5: nothing to show');
  }
}