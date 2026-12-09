/**
 * UFRS Account 21: Account Approval Request email (AccountApprovalEmailController, the
 * AccountApprovalEmailBody component / Account_Approval_Request template / preview page) and the
 * reply-by-email handler (AccountApprovalEmailHandler).
 *
 * Pending approval requests are real (insert with Submitted For Approval, then
 * Approval.ProcessSubmitRequest, same as AccountStatusLifecycleTest) so the handler's own
 * sender / work item matching is exercised. The testWorkitem seam covers the paths that need a
 * specific actor. Approvals use many governor limits: accounts are inserted before startTest.
 */
@IsTest
private class AccountApprovalEmailTest {
  private static final String APPR1 = 'aae.appr1@acc21test.invalid';
  private static final String APPR2 = 'aae.appr2@acc21test.invalid';
  private static final String APPR3 = 'aae.appr3@acc21test.invalid';
  private static final String DELEGATE = 'aae.deleg@acc21test.invalid';
  private static final String OTHER = 'aae.other@acc21test.invalid';
  private static final String STD_USER = 'aae.std@acc21test.invalid';
  private static final String NO_ACCESS = 'aae.noacc@acc21test.invalid';
  private static final String SHARED_EMAIL = 'aae.shared@acc21test.invalid';
  private static final String SUBMITTED = 'Submitted For Approval';

  private static Integer seq = 0;

  @TestSetup
  static void setup() {
    System.runAs(new User(Id = UserInfo.getUserId())) {
      Id admin = profileId('System Administrator');
      Id sales = profileId('PGP Minimum Access Profile');
      User a1 = newUser(admin, APPR1, 'aaeap1', 'Asha', 'Approver One');
      User a2 = newUser(admin, APPR2, 'aaeap2', null, 'Approver Two');
      User a3 = newUser(admin, APPR3, 'aaeap3', 'Anil', 'Approver Three');
      User del = newUser(sales, DELEGATE, 'aaedel', 'Dee', 'Delegate');
      User oth = newUser(sales, OTHER, 'aaeoth', 'Olga', 'Other');
      User std = newUser(
        profileId('Standard User'),
        STD_USER,
        'aaestd',
        'Stan',
        'Standard'
      );
      User na = newUser(
        profileId('Minimum Access - Salesforce'),
        NO_ACCESS,
        'aaena',
        'Nora',
        'NoAccess'
      );
      insert new List<User>{ a1, a2, a3, del, oth, std, na };
      // approver 1 has a delegate (delegated approver path of the handler)
      update new User(Id = a1.Id, DelegatedApproverId = del.Id);
      // sales users hold Account_Field_Access, which grants Apex access to AccountApprovalEmailController
      // (needed to render the approval email when a sales user's decision moves the request to the next step)
      Id psId = [
        SELECT Id
        FROM PermissionSet
        WHERE Name = 'Account_Field_Access'
        LIMIT 1
      ]
      .Id;
      insert new List<PermissionSetAssignment>{
        new PermissionSetAssignment(
          AssigneeId = del.Id,
          PermissionSetId = psId
        ),
        new PermissionSetAssignment(AssigneeId = oth.Id, PermissionSetId = psId)
      };
    }
    insert new List<Account>{
      fullAccount('AAE Full Account'),
      new Account(
        Name = 'AAE Empty Account',
        Country__c = 'IN',
        RecordTypeId = rtId('Branch')
      )
    };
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
      SELECT Id, Name, FirstName, LastName, Email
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

  private static Account fullAccount(String name) {
    return new Account(
      Name = name,
      Country__c = 'IN',
      RecordTypeId = rtId('Branch'),
      Company_Alias_Name__c = 'AAE Alias',
      Line_of_Business__c = 'Cosmetic & Perfume (CP)',
      Category__c = 'CP01', // dependent on Line of Business (CP01 is valid under Cosmetic & Perfume)
      Sub_Category__c = 'CPCP', // dependent on Category (CPCP is valid under CP01)
      Type = 'Customer - Direct',
      CSR__c = 'Amber Counts',
      Annual_Volume__c = 1234567,
      Requested_Release_Quantities__c = 50000,
      Pack_Out_Required__c = 'Yes',
      Pallet_Height__c = 'Full Height',
      FOB_Port__c = 'Nhava Sheva',
      Target_Price_Based_on_FOB_Terms__c = 1.5,
      Storage_Terms_SAP__c = '014-DAY',
      Annual_Sales_Value__c = 2500000,
      Line_of_Credit_Requested__c = 75000.5,
      Additional_Comments__c = 'Strong repeat customer'
    );
  }

  private static Account byName(String name) {
    return [
      SELECT Id, Name, CurrencyIsoCode
      FROM Account
      WHERE Name = :name
      LIMIT 1
    ];
  }

  private static String label(Schema.SObjectField f, String value) {
    for (Schema.PicklistEntry e : f.getDescribe().getPicklistValues()) {
      if (e.getValue() == value) {
        return e.getLabel();
      }
    }
    return null;
  }

  private static AccountApprovalEmailController ctl(Id accId) {
    AccountApprovalEmailController c = new AccountApprovalEmailController();
    c.accountId = accId;
    return c;
  }

  private static String val(
    List<AccountApprovalEmailController.Row> rows,
    String rowLabel
  ) {
    for (AccountApprovalEmailController.Row r : rows) {
      if (r.label == rowLabel) {
        return r.value;
      }
    }
    return 'ROW NOT FOUND: ' + rowLabel;
  }

  private static Integer indexOfRow(
    List<AccountApprovalEmailController.Row> rows,
    String rowLabel
  ) {
    for (Integer i = 0; i < rows.size(); i++) {
      if (rows[i].label == rowLabel) {
        return i;
      }
    }
    return -1;
  }

  private static Boolean hasRow(
    List<AccountApprovalEmailController.Row> rows,
    String rowLabel
  ) {
    return indexOfRow(rows, rowLabel) >= 0;
  }

  private static Integer countRowsStartingWith(
    List<AccountApprovalEmailController.Row> rows,
    String prefix
  ) {
    Integer n = 0;
    for (AccountApprovalEmailController.Row r : rows) {
      if (r.label.startsWith(prefix)) {
        n++;
      }
    }
    return n;
  }

  private static List<String> picklistValues(Schema.SObjectField f) {
    List<String> out = new List<String>();
    for (Schema.PicklistEntry e : f.getDescribe().getPicklistValues()) {
      if (e.isActive()) {
        out.add(e.getValue());
      }
    }
    return out;
  }

  private static Sales_Area__c area(
    Id accId,
    String org,
    String channel,
    String division,
    String payment,
    String inco,
    String location
  ) {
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

  private static String creditRowLabel(String segment) {
    return 'SAP credit limit (' +
      label(Credit_Management_Detail__c.Credit_Segment__c, segment) +
      ')';
  }

  private static Credit_Management_Detail__c creditDetail(
    Id accId,
    String segment,
    Decimal limitDefined
  ) {
    return new Credit_Management_Detail__c(
      Account__c = accId,
      Credit_Segment__c = segment,
      Limit_Defined__c = limitDefined
    );
  }

  /** Credit Management Detail inserts start their own approval flow: switch it off for the test user. */
  private static void skipCreditFlows() {
    insert new Flow_On_Off_Settings__c(
      SetupOwnerId = UserInfo.getUserId(),
      Skip_Credit_Management_Flows__c = true
    );
  }

  private static ContentVersion file(
    String title,
    String docType,
    Id parentId
  ) {
    return new ContentVersion(
      Title = title,
      PathOnClient = title + '.pdf',
      VersionData = Blob.valueOf('x'),
      ContentVersion__c = docType,
      FirstPublishLocationId = parentId
    );
  }

  private static ProcessInstanceWorkitem fakeItem(Id actorId) {
    return (ProcessInstanceWorkitem) JSON.deserialize(
      '{"attributes":{"type":"ProcessInstanceWorkitem"},"Id":"04i000000000001AAA","ActorId":"' +
        actorId +
        '"}',
      ProcessInstanceWorkitem.class
    );
  }

  private static Messaging.InboundEmail inbound(
    String subject,
    String body,
    String fromAddr
  ) {
    Messaging.InboundEmail e = new Messaging.InboundEmail();
    e.subject = subject;
    e.plainTextBody = body;
    e.fromAddress = fromAddr;
    return e;
  }

  private static Messaging.InboundEmailResult send(Messaging.InboundEmail e) {
    return new AccountApprovalEmailHandler()
      .handleInboundEmail(e, new Messaging.InboundEnvelope());
  }

  /** Branch with the three approvers set, inserted already "Submitted" so the update-only auto-submit does not fire. */
  private static Account pendingAccount() {
    seq++;
    Account a = new Account(
      Name = 'AAE Approval ' + seq,
      Country__c = 'IN',
      RecordTypeId = rtId('Branch'),
      Accout_Status__c = 'Prospect',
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
    Assert.isTrue(
      res.isSuccess(),
      'Precondition: approval submitted: ' + res.getErrors()
    );
  }

  private static String stepComment(Id accId, String status) {
    return [
      SELECT Comments
      FROM ProcessInstanceStep
      WHERE ProcessInstance.TargetObjectId = :accId AND StepStatus = :status
      LIMIT 1
    ]
    .Comments;
  }

  private static Integer pendingCount(Id accId) {
    return [
      SELECT COUNT()
      FROM ProcessInstance
      WHERE TargetObjectId = :accId AND Status = 'Pending'
    ];
  }

  // ------------------------------------------------------------------ controller: fmt

  @IsTest
  static void fmtFormatsThousandsAndDecimals() {
    Assert.isNull(
      AccountApprovalEmailController.fmt(null, 2),
      'null stays null'
    );
    Assert.areEqual(
      '0',
      AccountApprovalEmailController.fmt(0, 0),
      'zero, no decimals'
    );
    Assert.areEqual(
      '0.00',
      AccountApprovalEmailController.fmt(0, 2),
      'zero, 2 decimals'
    );
    Assert.areEqual(
      '999',
      AccountApprovalEmailController.fmt(999, 0),
      '999 has no separator'
    );
    Assert.areEqual(
      '1,000',
      AccountApprovalEmailController.fmt(1000, 0),
      '1,000'
    );
    Assert.areEqual(
      '1,234,567.50',
      AccountApprovalEmailController.fmt(1234567.5, 2),
      'millions with decimals'
    );
    Assert.areEqual(
      '-1,234.50',
      AccountApprovalEmailController.fmt(-1234.5, 2),
      'negative'
    );
    Assert.areEqual(
      '-999',
      AccountApprovalEmailController.fmt(-999, 0),
      'negative without separator'
    );
    Assert.areEqual(
      '1.01',
      AccountApprovalEmailController.fmt(1.005, 2),
      'half up at 2 decimals'
    );
    Assert.areEqual(
      '3',
      AccountApprovalEmailController.fmt(2.5, 0),
      'half up at 0 decimals'
    );
    Assert.areEqual(
      '1,000,000',
      AccountApprovalEmailController.fmt(999999.5, 0),
      'rounding carries into the separator'
    );
    Assert.areEqual(
      '100,000',
      AccountApprovalEmailController.fmt(100000, 0),
      'six digits'
    );
  }

  // ------------------------------------------------------------------ controller: rows

  @IsTest
  static void rowsShowAllFilledFieldsFormatted() {
    Account a = byName('AAE Full Account');
    AccountApprovalEmailController c = ctl(a.Id);

    List<AccountApprovalEmailController.Row> d = c.getAccountDetails();
    Assert.areEqual(7, d.size(), 'Account details rows');
    Assert.areEqual('AAE Full Account', val(d, 'Account Name'), 'name');
    Assert.areEqual('AAE Alias', val(d, 'Alias Company Name'), 'alias');
    Assert.areEqual(
      label(Account.Line_of_Business__c, 'Cosmetic & Perfume (CP)'),
      val(d, 'Line of Business'),
      'LOB by label'
    );
    Assert.areEqual(
      label(Account.Category__c, 'CP01'),
      val(d, 'Category'),
      'category by label'
    );
    Assert.areEqual(
      label(Account.Sub_Category__c, 'CPCP'),
      val(d, 'Sub Category'),
      'sub category by label'
    );
    Assert.areEqual(
      label(Account.Type, 'Customer - Direct'),
      val(d, 'Type'),
      'type by label'
    );
    Assert.areEqual(
      label(Account.CSR__c, 'Amber Counts'),
      val(d, 'CSR'),
      'CSR by label'
    );

    List<AccountApprovalEmailController.Row> m = c.getCommercialInfo();
    Assert.areEqual(7, m.size(), 'Commercial rows (terms live on Sales Areas)');
    Assert.areEqual(
      '1,234,567 units',
      val(m, 'Annual Volume'),
      'annual volume'
    );
    Assert.areEqual(
      '50,000 units / quarter',
      val(m, 'Requested Release Quantities'),
      'release quantities'
    );
    Assert.areEqual(
      label(Account.Pack_Out_Required__c, 'Yes'),
      val(m, 'Pack Out Required'),
      'pack out'
    );
    Assert.areEqual(
      label(Account.Pallet_Height__c, 'Full Height'),
      val(m, 'Pallet Height'),
      'pallet height'
    );
    Assert.areEqual('Nhava Sheva', val(m, 'FOB Port'), 'FOB port');
    Assert.areEqual(
      'USD 1.50 / unit',
      val(m, 'Target Price Based on FOB Terms'),
      'target price'
    );
    Assert.areEqual(
      label(Account.Storage_Terms_SAP__c, '014-DAY'),
      val(m, 'Storage Terms'),
      'storage terms (SAP field)'
    );

    List<AccountApprovalEmailController.Row> s = c.getSalesRecommendation();
    Assert.areEqual(3, s.size(), 'Sales recommendation rows');
    Assert.areEqual(
      'USD 2,500,000',
      val(s, 'Estimated Annual Sales Value'),
      'sales value'
    );
    Assert.areEqual(
      a.CurrencyIsoCode + ' 75,000.50',
      val(s, 'Requested credit limit'),
      'requested credit limit with the account currency'
    );
    Assert.areEqual(
      'Strong repeat customer',
      val(s, 'Additional Comments'),
      'comments'
    );
  }

  @IsTest
  static void rowsShowDashForBlankFields() {
    AccountApprovalEmailController c = ctl(byName('AAE Empty Account').Id);

    List<AccountApprovalEmailController.Row> d = c.getAccountDetails();
    Assert.areEqual(
      'AAE Empty Account',
      val(d, 'Account Name'),
      'name always present'
    );
    Assert.areEqual('-', val(d, 'Alias Company Name'), 'blank alias');

    List<AccountApprovalEmailController.Row> m = c.getCommercialInfo();
    Assert.areEqual(
      '-',
      val(m, 'Annual Volume'),
      'blank volume has no "units" suffix'
    );
    Assert.areEqual(
      '-',
      val(m, 'Requested Release Quantities'),
      'blank release quantities'
    );
    Assert.areEqual('-', val(m, 'FOB Port'), 'blank port');
    Assert.areEqual(
      '-',
      val(m, 'Target Price Based on FOB Terms'),
      'blank target price has no "USD" prefix'
    );

    List<AccountApprovalEmailController.Row> s = c.getSalesRecommendation();
    Assert.areEqual(
      '-',
      val(s, 'Estimated Annual Sales Value'),
      'blank sales value'
    );
    Assert.areEqual(
      '-',
      val(s, 'Requested credit limit'),
      'blank requested credit limit has no currency prefix'
    );
    Assert.areEqual('-', val(s, 'Additional Comments'), 'blank comments');
  }

  // ------------------------------------------------------------------ controller: terms rows (UFRS Account 58)

  @IsTest
  static void accountWithoutChildRecordsShowsNoTermsRows() {
    AccountApprovalEmailController c = ctl(byName('AAE Full Account').Id);
    List<AccountApprovalEmailController.Row> m = c.getCommercialInfo();
    List<AccountApprovalEmailController.Row> s = c.getSalesRecommendation();

    Assert.isFalse(
      hasRow(m, 'FOB Terms'),
      'the retired Account Incoterms row is gone, even with no Sales Area'
    );
    Assert.isFalse(
      hasRow(s, 'Payment terms recommended'),
      'the retired Account Payment Terms row is gone, even with no Sales Area'
    );
    Assert.areEqual(
      0,
      countRowsStartingWith(m, 'Sales Area') +
      countRowsStartingWith(s, 'Sales Area'),
      'no Sales Area rows'
    );
    Assert.areEqual(
      0,
      countRowsStartingWith(s, 'Company Code'),
      'no Company Code rows'
    );
    Assert.areEqual(
      0,
      countRowsStartingWith(s, 'SAP credit limit'),
      'no SAP credit limit rows'
    );
    Assert.isFalse(hasRow(s, 'Change requested'), 'no change summary row');
    Assert.isFalse(
      hasRow(s, 'Credit Limit recommended'),
      'the old credit recommendation row is gone'
    );
  }

  @IsTest
  static void changeSummaryIsShownFirstWhenPresent() {
    String summary =
      'Sales Area 1100/01/00: Payment Terms 0001 ' +
      String.fromCharArray(new List<Integer>{ 8594 }) +
      ' 0002';
    Account a = fullAccount('AAE Summary Account');
    a.Approval_Change_Summary__c = summary;
    insert a;

    List<AccountApprovalEmailController.Row> s = ctl(a.Id)
      .getSalesRecommendation();

    Assert.areEqual(4, s.size(), 'Change row plus the three standard rows');
    Assert.areEqual('Change requested', s[0].label, 'change row first');
    Assert.areEqual(summary, s[0].value, 'summary text as stored');
  }

  @IsTest
  static void changeSummaryRowIsOmittedWhenBlank() {
    List<AccountApprovalEmailController.Row> s = ctl(
        byName('AAE Empty Account').Id
      )
      .getSalesRecommendation();

    Assert.isFalse(hasRow(s, 'Change requested'), 'no row for a blank summary');
    Assert.areEqual(3, s.size(), 'only the standard rows');
  }

  @IsTest
  static void salesAreasShowTermsPerAreaWithLabelsAndSkipDeactivated() {
    Account full = byName('AAE Full Account');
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
    String first = areaLabel('1100', '01', '00');
    String second = areaLabel('1100', '02', 'CP');
    String deactivated = areaLabel('2100', '01', '00');

    AccountApprovalEmailController c = ctl(full.Id);
    List<AccountApprovalEmailController.Row> m = c.getCommercialInfo();
    List<AccountApprovalEmailController.Row> s = c.getSalesRecommendation();

    Assert.areEqual(
      label(Sales_Area__c.Inco_Terms__c, 'CIF') + ' (Pune)',
      val(m, first + ' - Incoterms'),
      'Incoterms by label with the location in parentheses'
    );
    Assert.areEqual(
      '-',
      val(m, second + ' - Incoterms'),
      'blank Incoterms is a dash, the location alone is not shown'
    );
    Assert.areEqual(
      label(Sales_Area__c.Payment_Terms__c, '0001'),
      val(s, first + ' - Payment Terms'),
      'Payment Terms by label'
    );
    Assert.areEqual(
      label(Sales_Area__c.Payment_Terms__c, '0002'),
      val(s, second + ' - Payment Terms'),
      'second area Payment Terms by label'
    );
    Assert.isTrue(
      indexOfRow(s, first + ' - Payment Terms') <
      indexOfRow(s, second + ' - Payment Terms'),
      'areas ordered by Sales Org / Channel / Division'
    );
    Assert.isFalse(
      hasRow(m, 'FOB Terms'),
      'Account Incoterms row dropped once Sales Areas exist'
    );
    Assert.isFalse(
      hasRow(s, 'Payment terms recommended'),
      'Account Payment Terms row dropped once Sales Areas exist'
    );
    Assert.isFalse(
      hasRow(s, deactivated + ' - Payment Terms'),
      'deactivated area excluded (terms)'
    );
    Assert.isFalse(
      hasRow(m, deactivated + ' - Incoterms'),
      'deactivated area excluded (Incoterms)'
    );
    Assert.areEqual(
      2,
      countRowsStartingWith(s, 'Sales Area'),
      'two Payment Terms rows'
    );
    Assert.areEqual(
      2,
      countRowsStartingWith(m, 'Sales Area'),
      'two Incoterms rows'
    );
  }

  @IsTest
  static void companyCodeDetailsShowPaymentTermsRows() {
    Account full = byName('AAE Full Account');
    insert new List<Company_Code_Detail__c>{
      new Company_Code_Detail__c(
        Account__c = full.Id,
        Company_Code__c = '1100',
        Payment_Terms__c = '0002'
      ),
      new Company_Code_Detail__c(Account__c = full.Id, Company_Code__c = '2100')
    };

    List<AccountApprovalEmailController.Row> s = ctl(full.Id)
      .getSalesRecommendation();

    String firstRow =
      'Company Code ' +
      label(Company_Code_Detail__c.Company_Code__c, '1100') +
      ' - Payment Terms';
    String secondRow =
      'Company Code ' +
      label(Company_Code_Detail__c.Company_Code__c, '2100') +
      ' - Payment Terms';
    Assert.areEqual(
      label(Company_Code_Detail__c.Payment_Terms__c, '0002'),
      val(s, firstRow),
      'Company Code Payment Terms by label'
    );
    Assert.areEqual(
      '-',
      val(s, secondRow),
      'blank Company Code terms is a dash'
    );
    Assert.areEqual(
      2,
      countRowsStartingWith(s, 'Company Code'),
      'one row per company code'
    );
    Assert.isTrue(
      indexOfRow(s, firstRow) < indexOfRow(s, 'Requested credit limit'),
      'company code rows come before the credit rows'
    );
  }

  @IsTest
  static void sapCreditLimitsListOneRowPerSegmentAndSkipUndefinedLimits() {
    Account full = byName('AAE Full Account');
    skipCreditFlows();
    insert new List<Credit_Management_Detail__c>{
      creditDetail(full.Id, '0000', 12000.5),
      creditDetail(full.Id, '0001', null),
      creditDetail(full.Id, '1100', 0)
    };

    List<AccountApprovalEmailController.Row> s = ctl(full.Id)
      .getSalesRecommendation();

    Assert.areEqual(
      '12,000.50',
      val(s, creditRowLabel('0000')),
      'defined limit formatted'
    );
    Assert.areEqual(
      '0.00',
      val(s, creditRowLabel('1100')),
      'a zero limit is still a defined limit'
    );
    Assert.isFalse(
      hasRow(s, creditRowLabel('0001')),
      'segment without a defined limit is skipped'
    );
    Assert.areEqual(
      2,
      countRowsStartingWith(s, 'SAP credit limit'),
      'only defined limits listed'
    );
    Assert.isTrue(
      indexOfRow(s, 'Requested credit limit') <
      indexOfRow(s, creditRowLabel('0000')),
      'SAP limits follow the requested limit'
    );
  }

  @IsTest
  static void requestedCreditLimitShowsDashWhenNotRequested() {
    List<AccountApprovalEmailController.Row> s = ctl(
        byName('AAE Empty Account').Id
      )
      .getSalesRecommendation();

    Assert.areEqual(
      '-',
      val(s, 'Requested credit limit'),
      'no request: dash without a currency'
    );
  }

  @IsTest
  static void queryCountDoesNotGrowWithTheNumberOfChildRows() {
    Account empty = byName('AAE Empty Account');
    Account full = byName('AAE Full Account');
    skipCreditFlows();

    List<Sales_Area__c> areas = new List<Sales_Area__c>();
    for (String org : picklistValues(Sales_Area__c.Sales_Org__c)) {
      for (String ch : picklistValues(Sales_Area__c.Distribution_Channel__c)) {
        for (String div : picklistValues(Sales_Area__c.Division__c)) {
          if (areas.size() < 24) {
            areas.add(area(full.Id, org, ch, div, '0001', 'CIF', 'Pune'));
          }
        }
      }
    }
    insert areas;
    List<Company_Code_Detail__c> codes = new List<Company_Code_Detail__c>();
    for (String code : picklistValues(Company_Code_Detail__c.Company_Code__c)) {
      codes.add(
        new Company_Code_Detail__c(
          Account__c = full.Id,
          Company_Code__c = code,
          Payment_Terms__c = '0001'
        )
      );
    }
    insert codes;
    List<Credit_Management_Detail__c> creditRows = new List<Credit_Management_Detail__c>();
    for (
      String seg : picklistValues(Credit_Management_Detail__c.Credit_Segment__c)
    ) {
      creditRows.add(creditDetail(full.Id, seg, 1000));
    }
    insert creditRows;

    Integer before = Limits.getQueries();
    AccountApprovalEmailController emptyCtl = ctl(empty.Id);
    emptyCtl.getAccountDetails();
    emptyCtl.getCommercialInfo();
    emptyCtl.getSalesRecommendation();
    Integer emptyQueries = Limits.getQueries() - before;

    before = Limits.getQueries();
    AccountApprovalEmailController fullCtl = ctl(full.Id);
    fullCtl.getAccountDetails();
    List<AccountApprovalEmailController.Row> m = fullCtl.getCommercialInfo();
    List<AccountApprovalEmailController.Row> s = fullCtl.getSalesRecommendation();
    Integer fullQueries = Limits.getQueries() - before;

    Assert.areEqual(
      24,
      countRowsStartingWith(m, 'Sales Area'),
      'all Sales Areas rendered (Incoterms)'
    );
    Assert.areEqual(
      24,
      countRowsStartingWith(s, 'Sales Area'),
      'all Sales Areas rendered (terms)'
    );
    Assert.areEqual(
      codes.size(),
      countRowsStartingWith(s, 'Company Code'),
      'all company codes rendered'
    );
    Assert.areEqual(
      creditRows.size(),
      countRowsStartingWith(s, 'SAP credit limit'),
      'all credit segments rendered'
    );
    Assert.areEqual(
      emptyQueries,
      fullQueries,
      'one query per related object, independent of the number of child rows'
    );
  }

  // ------------------------------------------------------------------ controller: re-approval email (UFRS Account 58)

  // the change summaries use the Unicode arrow (U+2192)
  private static final String ARROW =
    ' ' +
    String.fromCharArray(new List<Integer>{ 8594 }) +
    ' ';

  /** Account with the given change summary; sapCode null = not SAP-coded (a prospect). */
  private static Account summaryAccount(
    String name,
    String summary,
    String sapCode
  ) {
    seq++;
    Account a = fullAccount(name + ' ' + seq);
    a.Approval_Change_Summary__c = summary;
    a.AccountNumber = sapCode == null ? null : sapCode + String.valueOf(1000 + seq);
    insert a;
    return [
      SELECT Id, Name, CurrencyIsoCode
      FROM Account
      WHERE Id = :a.Id
    ];
  }

  private static List<AccountApprovalEmailController.ChangeRow> changeRowsOf(
    Account a
  ) {
    return ctl(a.Id).getChangeRows();
  }

  @IsTest
  static void isReapprovalNeedsBothSapCodeAndChangeSummary() {
    Account both = summaryAccount('AAE Re Both', 'Sales Area 1100/01/00: Incoterms CIF' + ARROW + 'CFR', '58');
    Account prospectWithSummary = summaryAccount('AAE Re Prospect', 'Requested credit limit 25000' + ARROW + '50000', null);
    Account activeNoSummary = summaryAccount('AAE Re NoSummary', null, '58');
    Account prospectNoSummary = summaryAccount('AAE Re Plain', null, null);

    Assert.isTrue(ctl(both.Id).getIsReapproval(), 'SAP-coded account with a change summary');
    Assert.isFalse(
      ctl(prospectWithSummary.Id).getIsReapproval(),
      'a prospect is a new-account approval even with a summary'
    );
    Assert.isFalse(
      ctl(activeNoSummary.Id).getIsReapproval(),
      'an active account without a change summary is a new-style approval'
    );
    Assert.isFalse(
      ctl(prospectNoSummary.Id).getIsReapproval(),
      'neither SAP code nor summary'
    );
  }

  @IsTest
  static void changeRowsForSalesAreaShowLabelsOnBothSidesOfTheArrow() {
    Account a = summaryAccount(
      'AAE Re Area',
      'Sales Area 1100/01/00: Payment Terms 0001' +
        ARROW +
        '0002; Incoterms CIF' +
        ARROW +
        'CFR',
      '58'
    );

    List<AccountApprovalEmailController.ChangeRow> rows = changeRowsOf(a);

    Assert.areEqual(2, rows.size(), 'One row per changed field');
    Assert.areEqual('Payment Terms', rows[0].field, 'payment row field');
    Assert.areEqual('Sales Area 1100/01/00', rows[0].location, 'payment row location');
    Assert.areEqual(
      label(Sales_Area__c.Payment_Terms__c, '0001'),
      rows[0].oldValue,
      'old payment terms by picklist label'
    );
    Assert.areEqual(
      label(Sales_Area__c.Payment_Terms__c, '0002'),
      rows[0].newValue,
      'new payment terms by picklist label'
    );
    Assert.areEqual('Incoterms', rows[1].field, 'incoterms row field');
    Assert.areEqual('Sales Area 1100/01/00', rows[1].location, 'incoterms row location');
    Assert.areEqual(
      label(Sales_Area__c.Inco_Terms__c, 'CIF'),
      rows[1].oldValue,
      'old incoterms by picklist label'
    );
    Assert.areEqual(
      label(Sales_Area__c.Inco_Terms__c, 'CFR'),
      rows[1].newValue,
      'new incoterms by picklist label'
    );
  }

  @IsTest
  static void changeRowsForCompanyCodeUseTheCompanyCodePaymentTermsLabels() {
    Account a = summaryAccount(
      'AAE Re Code',
      'Company Code 1100: Payment Terms 0001' + ARROW + '0002',
      '58'
    );

    List<AccountApprovalEmailController.ChangeRow> rows = changeRowsOf(a);

    Assert.areEqual(1, rows.size(), 'one change');
    Assert.areEqual('Payment Terms', rows[0].field, 'field');
    Assert.areEqual('Company Code 1100', rows[0].location, 'location');
    Assert.areEqual(
      label(Company_Code_Detail__c.Payment_Terms__c, '0001'),
      rows[0].oldValue,
      'old Company Code Payment Terms label'
    );
    Assert.areEqual(
      label(Company_Code_Detail__c.Payment_Terms__c, '0002'),
      rows[0].newValue,
      'new Company Code Payment Terms label'
    );
  }

  @IsTest
  static void changeRowForRequestedCreditShowsCurrencyAndThousands() {
    Account a = summaryAccount(
      'AAE Re Credit',
      'Requested credit limit 25000' + ARROW + '50000',
      '58'
    );

    List<AccountApprovalEmailController.ChangeRow> rows = changeRowsOf(a);

    Assert.areEqual(1, rows.size(), 'one change');
    Assert.areEqual('Requested Credit Limit', rows[0].field, 'capitalised field');
    Assert.areEqual('Account', rows[0].location, 'no prefix means the account itself');
    Assert.areEqual(a.CurrencyIsoCode + ' 25,000.00', rows[0].oldValue, 'old amount with currency');
    Assert.areEqual(a.CurrencyIsoCode + ' 50,000.00', rows[0].newValue, 'new amount with currency');
  }

  @IsTest
  static void changeRowShowsABlankNewValueAsEmpty() {
    Account a = summaryAccount(
      'AAE Re Blank',
      'Sales Area 1100/01/00: Payment Terms 0001' + ARROW + '(blank)',
      '58'
    );

    List<AccountApprovalEmailController.ChangeRow> rows = changeRowsOf(a);

    Assert.areEqual(1, rows.size(), 'one change');
    Assert.areEqual(
      label(Sales_Area__c.Payment_Terms__c, '0001'),
      rows[0].oldValue,
      'old value by label'
    );
    Assert.areEqual('(empty)', rows[0].newValue, 'a cleared value reads (empty)');
  }

  @IsTest
  static void changeRowForUnknownTextShowsTheRawText() {
    Account a = summaryAccount('AAE Re Unknown', 'Something unexpected changed', '58');

    List<AccountApprovalEmailController.ChangeRow> rows = changeRowsOf(a);

    Assert.areEqual(1, rows.size(), 'one row');
    Assert.areEqual('Change', rows[0].field, 'generic field');
    Assert.areEqual('Account', rows[0].location, 'no prefix means the account itself');
    Assert.areEqual('-', rows[0].oldValue, 'no old value');
    Assert.areEqual('Something unexpected changed', rows[0].newValue, 'raw text as the new value');
  }

  @IsTest
  static void changeRowForUnknownTextWithAPrefixKeepsTheLocation() {
    Account a = summaryAccount('AAE Re Unknown2', 'Sales Area 1100/01/00: Something odd', '58');

    List<AccountApprovalEmailController.ChangeRow> rows = changeRowsOf(a);

    Assert.areEqual(1, rows.size(), 'one row');
    Assert.areEqual('Change', rows[0].field, 'generic field');
    Assert.areEqual('Sales Area 1100/01/00', rows[0].location, 'prefix kept as the location');
    Assert.areEqual('Something odd', rows[0].newValue, 'raw text');
  }

  @IsTest
  static void changeRowsAreEmptyForABlankSummary() {
    Assert.areEqual(
      0,
      ctl(byName('AAE Full Account').Id).getChangeRows().size(),
      'no summary, no rows'
    );
  }

  @IsTest
  static void changedByIsTheLastModifier() {
    Account a = summaryAccount(
      'AAE Re By',
      'Requested credit limit 25000' + ARROW + '50000',
      '58'
    );

    Assert.areEqual(
      UserInfo.getName(),
      ctl(a.Id).getChangedBy(),
      'name of the user who last modified the account'
    );
  }

  /** Renders the stored template (subject + the component HTML) for the account, as the approver. */
  private static Messaging.SingleEmailMessage render(Id accId) {
    EmailTemplate t = [
      SELECT Id
      FROM EmailTemplate
      WHERE DeveloperName = 'Account_Approval_Request'
      LIMIT 1
    ];
    return Messaging.renderStoredEmailTemplate(t.Id, user(APPR1).Id, accId);
  }

  // PageReference.getContent() is not allowed in tests, so the component output is checked through the
  // stored template, which renders the same AccountApprovalEmailBody component.
  @IsTest
  static void reapprovalEmailShowsOnlyTheChanges() {
    Account a = summaryAccount(
      'AAE Re Mail',
      'Sales Area 1100/01/00: Incoterms CIF' + ARROW + 'CFR',
      '58'
    );

    Messaging.SingleEmailMessage m = render(a.Id);

    Assert.isTrue(
      m.getSubject().startsWith('Account Re-approval Request'),
      'subject: ' + m.getSubject()
    );
    Assert.isTrue(m.getSubject().contains(a.Name), 'subject carries the account: ' + m.getSubject());
    String html = m.getHtmlBody();
    Assert.isTrue(html.contains('What changed'), 'changes section');
    Assert.isTrue(html.contains('After (needs approval)'), 'table header for the new value');
    Assert.isTrue(
      html.contains('Sales Area 1100/01/00') && html.contains('Incoterms'),
      'change row rendered (field and location)'
    );
    Assert.isTrue(html.contains('Changed by'), 'changed-by line');
    Assert.isFalse(html.contains('Account Details'), 'no full account body on a re-approval');
    Assert.isFalse(html.contains('Sales Recommendation'), 'no sales recommendation on a re-approval');
  }

  @IsTest
  static void newAccountApprovalEmailKeepsTheFullBodyAndSubject() {
    Account a = summaryAccount('AAE New Mail', null, null);

    Messaging.SingleEmailMessage m = render(a.Id);

    Assert.isTrue(
      m.getSubject().startsWith('Account Approval Request'),
      'subject unchanged: ' + m.getSubject()
    );
    Assert.isFalse(m.getSubject().contains('Re-approval'), 'not a re-approval subject');
    String html = m.getHtmlBody();
    Assert.isTrue(html.contains('Account Details'), 'full account body');
    Assert.isTrue(html.contains('Sales Recommendation'), 'sales recommendation section');
    Assert.isFalse(html.contains('What changed'), 'no changes-only section');
    Assert.isFalse(html.contains('After (needs approval)'), 'no change table on a new account');
  }

  // ------------------------------------------------------------------ controller: approver name

  @IsTest
  static void approverNameUsesFirstNameThenLastNameThenFallback() {
    Account a = byName('AAE Empty Account');
    AccountApprovalEmailController c1 = ctl(a.Id);
    c1.approverUserId = user(APPR1).Id;
    Assert.areEqual('Asha', c1.getApproverName(), 'first name');

    AccountApprovalEmailController c2 = ctl(a.Id);
    c2.approverUserId = user(APPR2).Id;
    Assert.areEqual(
      'Approver Two',
      c2.getApproverName(),
      'last name when there is no first name'
    );

    AccountApprovalEmailController c3 = ctl(a.Id);
    Assert.areEqual(
      'Approver',
      c3.getApproverName(),
      'no recipient and no pending request'
    );
  }

  @IsTest
  static void pendingRequestFeedsNameAndLinks() {
    Account a = pendingAccount();
    Test.startTest();
    submit(a.Id);
    Test.stopTest();
    ProcessInstanceWorkitem wi = [
      SELECT Id, ActorId
      FROM ProcessInstanceWorkitem
      WHERE
        ProcessInstance.TargetObjectId = :a.Id
        AND ProcessInstance.Status = 'Pending'
    ];

    AccountApprovalEmailController preview = ctl(a.Id);
    Assert.areEqual(
      'Asha',
      preview.getApproverName(),
      'preview: greeting from the pending work item actor'
    );
    Assert.areEqual(
      String.valueOf(wi.Id),
      preview.getWorkitemId(),
      'work item id'
    );
    Assert.isTrue(
      preview.getApprovalUrl()
        .contains('/lightning/r/ProcessInstanceWorkitem/' + wi.Id + '/view'),
      'approval link opens the request: ' + preview.getApprovalUrl()
    );

    AccountApprovalEmailController forApprover = ctl(a.Id);
    forApprover.approverUserId = wi.ActorId;
    Assert.areEqual(
      String.valueOf(wi.Id),
      forApprover.getWorkitemId(),
      'work item of the recipient'
    );
  }

  // ------------------------------------------------------------------ controller: files

  @IsTest
  static void noFilesMeansNoDocumentList() {
    AccountApprovalEmailController c = ctl(byName('AAE Empty Account').Id);
    Assert.isFalse(c.getHasFiles(), 'no files');
    Assert.areEqual(0, c.getFileRows().size(), 'no rows');
    Assert.areEqual(0, c.getMoreFiles(), 'nothing more');
  }

  @IsTest
  static void filesListIncludesTypedAndUntypedExcludesCustomerAqlAndOtherRecords() {
    Account full = byName('AAE Full Account');
    Account empty = byName('AAE Empty Account');
    insert new List<ContentVersion>{
      file('Spec Sheet', 'Credit Application', full.Id),
      file('PO 4500', 'Purchase Order', full.Id),
      file('Untyped', null, full.Id),
      file('AQL Report', 'Customer AQL', full.Id),
      file('Other Account File', 'W-9', empty.Id)
    };

    AccountApprovalEmailController c = ctl(full.Id);
    Assert.isTrue(c.getHasFiles(), 'has files');
    Map<String, AccountApprovalEmailController.FileRow> byTitle = new Map<String, AccountApprovalEmailController.FileRow>();
    for (AccountApprovalEmailController.FileRow r : c.getFileRows()) {
      byTitle.put(r.title, r);
    }
    Assert.areEqual(
      3,
      byTitle.size(),
      'typed, Purchase Order and untyped listed: ' + byTitle.keySet()
    );
    Assert.areEqual(
      'Credit Application',
      byTitle.get('Spec Sheet.pdf').docType,
      'type and extension in the row'
    );
    Assert.areEqual(
      'Purchase Order',
      byTitle.get('PO 4500.pdf').docType,
      'Purchase Order typed file listed'
    );
    Assert.isNull(
      byTitle.get('Untyped.pdf').docType,
      'file without a type is listed with no type'
    );
    Assert.isFalse(
      byTitle.containsKey('AQL Report.pdf'),
      'Customer AQL excluded'
    );
    Assert.isFalse(
      byTitle.containsKey('Other Account File.pdf'),
      'file of another record not listed'
    );
    Id docId = [
      SELECT ContentDocumentId
      FROM ContentVersion
      WHERE Title = 'PO 4500'
    ]
    .ContentDocumentId;
    Assert.isTrue(
      byTitle.get('PO 4500.pdf')
        .url.endsWith('/lightning/r/ContentDocument/' + docId + '/view'),
      'file link: ' + byTitle.get('PO 4500.pdf').url
    );
    Assert.areEqual(0, c.getMoreFiles(), 'below the cap');
  }

  @IsTest
  static void moreThanTheCapIsSummarisedAsMore() {
    Account full = byName('AAE Full Account');
    Integer total = AccountApprovalEmailController.MAX_FILES + 3;
    List<ContentVersion> cvs = new List<ContentVersion>();
    for (Integer i = 0; i < total; i++) {
      cvs.add(file('Bulk ' + i, null, null));
    }
    insert cvs;
    List<ContentDocumentLink> links = new List<ContentDocumentLink>();
    for (ContentVersion cv : [
      SELECT ContentDocumentId
      FROM ContentVersion
      WHERE Title LIKE 'Bulk %'
    ]) {
      links.add(
        new ContentDocumentLink(
          LinkedEntityId = full.Id,
          ContentDocumentId = cv.ContentDocumentId,
          ShareType = 'V'
        )
      );
    }
    insert links;

    AccountApprovalEmailController c = ctl(full.Id);
    Assert.areEqual(
      AccountApprovalEmailController.MAX_FILES,
      c.getFileRows().size(),
      'capped rows'
    );
    Assert.areEqual(3, c.getMoreFiles(), '+3 more');
    Assert.isTrue(
      c.getFilesUrl()
        .contains(
          '/lightning/r/Account/' +
            full.Id +
            '/related/AttachedContentDocuments/view'
        ),
      c.getFilesUrl()
    );
  }

  @IsTest
  static void bulk251FilesRenderWithinLimits() {
    Account full = byName('AAE Full Account');
    List<ContentVersion> cvs = new List<ContentVersion>();
    Integer aql = 0;
    for (Integer i = 0; i < 251; i++) {
      String t = Math.mod(i, 10) == 0
        ? 'Customer AQL'
        : (Math.mod(i, 3) == 0 ? 'Purchase Order' : null);
      aql += t == 'Customer AQL' ? 1 : 0;
      cvs.add(file('Mass ' + i, t, null));
    }
    insert cvs;
    List<ContentDocumentLink> links = new List<ContentDocumentLink>();
    for (ContentVersion cv : [
      SELECT ContentDocumentId
      FROM ContentVersion
      WHERE Title LIKE 'Mass %'
    ]) {
      links.add(
        new ContentDocumentLink(
          LinkedEntityId = full.Id,
          ContentDocumentId = cv.ContentDocumentId,
          ShareType = 'V'
        )
      );
    }
    insert links;

    Integer queriesBefore = Limits.getQueries();
    AccountApprovalEmailController c = ctl(full.Id);
    Integer rows = c.getFileRows().size();
    Integer more = c.getMoreFiles();
    Boolean has = c.getHasFiles();
    Integer used = Limits.getQueries() - queriesBefore;

    Assert.isTrue(has, 'has files');
    Assert.areEqual(AccountApprovalEmailController.MAX_FILES, rows, '20 rows');
    Assert.areEqual(
      251 - aql - AccountApprovalEmailController.MAX_FILES,
      more,
      'the rest (without Customer AQL) is summarised'
    );
    Assert.isTrue(
      used <= 3,
      'two queries for the files, not per file: ' + used
    );
  }

  // ------------------------------------------------------------------ controller: links

  @IsTest
  static void linksAndMailtoFollowTheReplyAddressLabel() {
    Account a = byName('AAE Full Account');
    AccountApprovalEmailController c = ctl(a.Id);
    c.approverUserId = user(APPR1).Id;

    Assert.isTrue(
      c.getAccountUrl().endsWith('/lightning/r/Account/' + a.Id + '/view'),
      c.getAccountUrl()
    );
    Assert.areEqual(
      c.getAccountUrl(),
      c.getApprovalUrl(),
      'no pending request: the approval link is the account'
    );
    Assert.isNull(c.getWorkitemId(), 'no pending request');

    String addr = System.Label.Account_Approval_Reply_Address;
    if (String.isBlank(addr) || addr == '-') {
      Assert.isNull(c.getReplyAddress(), 'label "-" means no address');
      Assert.isNull(c.getApproveHref(), 'no approve button without an address');
      Assert.isNull(c.getRejectHref(), 'no reject button without an address');
    } else {
      Assert.areEqual(
        addr.trim(),
        c.getReplyAddress(),
        'address from the label'
      );
      Assert.isTrue(
        c.getApproveHref()
          .startsWith(
            'mailto:' + addr.trim() + '?subject=APPROVE%20%5BAA-' + a.Id
          ),
        c.getApproveHref()
      );
      Assert.isTrue(
        c.getRejectHref()
          .startsWith(
            'mailto:' + addr.trim() + '?subject=REJECT%20%5BAA-' + a.Id
          ),
        c.getRejectHref()
      );
      Assert.isTrue(
        c.getApproveHref().contains('Approval%20User%20ID'),
        'recipient in the reference block'
      );
    }
  }

  // ------------------------------------------------------------------ controller: rendering

  @IsTest
  static void previewPageRendersFilesBranch() {
    Account full = byName('AAE Full Account');
    insert new List<ContentVersion>{
      file('Rendered Spec', 'Purchase Order', full.Id)
    };
    // PageReference.getContent() is not supported in test methods: the preview page only passes
    // id / approver to the component, so drive the component's controller with the same inputs.
    PageReference p = Page.AccountApprovalEmailPreview;
    p.getParameters().put('id', full.Id);
    p.getParameters().put('approver', user(APPR1).Id);
    Test.setCurrentPage(p);
    AccountApprovalEmailController c = ctl(
      (Id) ApexPages.currentPage().getParameters().get('id')
    );
    c.approverUserId = (Id) ApexPages.currentPage()
      .getParameters()
      .get('approver');

    Assert.areEqual('Asha', c.getApproverName(), 'greeting');
    Assert.areEqual(
      'AAE Full Account',
      val(c.getAccountDetails(), 'Account Name'),
      'account name'
    );
    Assert.areEqual(
      '1,234,567 units',
      val(c.getCommercialInfo(), 'Annual Volume'),
      'formatted commercial value'
    );
    Assert.isTrue(c.getHasFiles(), 'files branch, not the empty one');
    Assert.areEqual(1, c.getFileRows().size(), 'one file listed');
    Assert.areEqual(
      'Rendered Spec.pdf',
      c.getFileRows()[0].title,
      'file listed'
    );
    Assert.areEqual(
      'Purchase Order',
      c.getFileRows()[0].docType,
      'file type listed'
    );
    Assert.isTrue(
      c.getFileRows()[0].url.contains('/lightning/r/'),
      'Lightning link'
    );
  }

  @IsTest
  static void previewPageRendersNoFilesBranch() {
    Account empty = byName('AAE Empty Account');
    PageReference p = Page.AccountApprovalEmailPreview;
    p.getParameters().put('id', empty.Id);
    Test.setCurrentPage(p);
    AccountApprovalEmailController c = ctl(
      (Id) ApexPages.currentPage().getParameters().get('id')
    );

    Assert.areEqual('Approver', c.getApproverName(), 'fallback greeting');
    Assert.isFalse(c.getHasFiles(), 'no-files branch');
    Assert.areEqual(0, c.getFileRows().size(), 'no file rows');
    Assert.isNotNull(c.getApprovalUrl(), 'a way to decide is shown');
  }

  @IsTest
  static void storedEmailTemplateRenders() {
    Account full = byName('AAE Full Account');
    insert new List<ContentVersion>{ file('Template Spec', null, full.Id) };
    EmailTemplate t = [
      SELECT Id
      FROM EmailTemplate
      WHERE DeveloperName = 'Account_Approval_Request'
      LIMIT 1
    ];
    Messaging.SingleEmailMessage m = Messaging.renderStoredEmailTemplate(
      t.Id,
      user(APPR1).Id,
      full.Id
    );
    Assert.isTrue(
      m.getSubject().contains('AAE Full Account'),
      'subject carries the account: ' + m.getSubject()
    );
    Assert.isTrue(
      m.getHtmlBody().contains('Dear Asha,'),
      'recipient first name'
    );
    Assert.isTrue(m.getHtmlBody().contains('Template Spec.pdf'), 'file listed');
  }

  @IsTest
  static void rendersForUsersWithoutAccountAccessOrFieldSecurity() {
    Account a = byName('AAE Full Account');
    Id accId = a.Id;
    for (String username : new List<String>{ NO_ACCESS, STD_USER }) {
      User u = user(username);
      System.runAs(u) {
        AccountApprovalEmailController c = ctl(accId);
        Assert.areEqual(
          'AAE Full Account',
          val(c.getAccountDetails(), 'Account Name'),
          username + ': account read in system mode'
        );
        Assert.areEqual(
          'USD 2,500,000',
          val(c.getSalesRecommendation(), 'Estimated Annual Sales Value'),
          username + ': hidden field still rendered'
        );
        Assert.areEqual(
          '1,234,567 units',
          val(c.getCommercialInfo(), 'Annual Volume'),
          username + ': commercial info'
        );
        Assert.isFalse(c.getHasFiles(), username + ': files query works');
        Assert.isNotNull(c.getApproverName(), username + ': name');
      }
    }
  }

  // ------------------------------------------------------------------ handler: parsing

  @IsTest
  static void parseAccountIdAcceptsSubjectAndBodyReferences() {
    Id accId = byName('AAE Full Account').Id;
    String id15 = String.valueOf(accId).substring(0, 15);
    Assert.areEqual(
      accId,
      AccountApprovalEmailHandler.parseAccountId(
        'APPROVE [AA-' + accId + '] x',
        null
      ),
      '18 char id'
    );
    Assert.areEqual(
      accId,
      AccountApprovalEmailHandler.parseAccountId(
        'APPROVE [AA-' + id15 + '] x',
        null
      ),
      '15 char id'
    );
    Assert.areEqual(
      accId,
      AccountApprovalEmailHandler.parseAccountId(
        'Changed subject',
        'APPROVED\nAccount: X\nAccount ID: ' + accId + '\nDecision: Approve'
      ),
      'body "Account ID:" fallback'
    );
    Assert.isNull(
      AccountApprovalEmailHandler.parseAccountId(
        'APPROVE [AA-' + UserInfo.getUserId() + ']',
        null
      ),
      'non-Account id'
    );
    Assert.isNull(
      AccountApprovalEmailHandler.parseAccountId(
        'APPROVE [AA-zzzzzzzzzzzzzzz]',
        null
      ),
      'garbage id'
    );
    Assert.isNull(
      AccountApprovalEmailHandler.parseAccountId('Hello', 'nothing here'),
      'no reference'
    );
    Assert.isNull(
      AccountApprovalEmailHandler.parseAccountId(null, null),
      'nulls'
    );
  }

  @IsTest
  static void parseActionReadsSubjectThenBody() {
    Assert.areEqual(
      'Approve',
      AccountApprovalEmailHandler.parseAction('APPROVE Account X', null),
      'APPROVE'
    );
    Assert.areEqual(
      'Approve',
      AccountApprovalEmailHandler.parseAction('Accept Account X', null),
      'ACCEPT'
    );
    Assert.areEqual(
      'Reject',
      AccountApprovalEmailHandler.parseAction('REJECT Account X', null),
      'REJECT'
    );
    Assert.areEqual(
      'Approve',
      AccountApprovalEmailHandler.parseAction('RE: APPROVE Account X', null),
      'RE: prefix'
    );
    Assert.areEqual(
      'Reject',
      AccountApprovalEmailHandler.parseAction('FW: RE: reject Account X', null),
      'FW: RE: prefixes, any case'
    );
    Assert.areEqual(
      'Approve',
      AccountApprovalEmailHandler.parseAction('Hello', 'APPROVED\nthanks'),
      'body first line APPROVED'
    );
    Assert.areEqual(
      'Approve',
      AccountApprovalEmailHandler.parseAction('Hello', 'yes\nthanks'),
      'body YES'
    );
    Assert.areEqual(
      'Reject',
      AccountApprovalEmailHandler.parseAction('Hello', 'No'),
      'body NO'
    );
    Assert.areEqual(
      'Reject',
      AccountApprovalEmailHandler.parseAction('Hello', '\n REJECTED'),
      'leading blank line'
    );
    Assert.isNull(
      AccountApprovalEmailHandler.parseAction('Hello', 'Thanks'),
      'nothing recognisable'
    );
    Assert.isNull(
      AccountApprovalEmailHandler.parseAction('Hello', 'Nope'),
      'NOPE is not NO'
    );
    Assert.isNull(AccountApprovalEmailHandler.parseAction(null, null), 'nulls');
  }

  @IsTest
  static void parseCommentsStripsPromptAndQuotedText() {
    Assert.areEqual(
      '',
      AccountApprovalEmailHandler.parseComments(null),
      'null body'
    );
    Assert.areEqual(
      '',
      AccountApprovalEmailHandler.parseComments('APPROVED\r\nComments: \r\n'),
      'prompt only'
    );
    Assert.areEqual(
      'Looks fine',
      AccountApprovalEmailHandler.parseComments(
        'APPROVED\nComments: Looks fine'
      ),
      'prompt stripped'
    );
    Assert.areEqual(
      'line one line two',
      AccountApprovalEmailHandler.parseComments(
        'REJECTED\nline one\n\nline two'
      ),
      'lines joined'
    );
    Assert.areEqual(
      'ok for now',
      AccountApprovalEmailHandler.parseComments(
        'APPROVED\nComments: ok for now\n\n\nIMPORTANT: Press Send to approve this request.\nDo not edit.\nAccount ID: 001'
      ),
      'stops at IMPORTANT:'
    );
    Assert.areEqual(
      'agreed',
      AccountApprovalEmailHandler.parseComments(
        'APPROVED\nagreed\n\nOn Mon, 16 Nov 2026 at 10:00, Someone <a@b.c> wrote:\n> old text'
      ),
      'stops at the quoted reply header'
    );
    String longBody = 'APPROVED\n' + 'x'.repeat(4500);
    Assert.areEqual(
      3900,
      AccountApprovalEmailHandler.parseComments(longBody).length(),
      'truncated to 3900'
    );
  }

  @IsTest
  static void approvalProcessConstantIsTheAccountProcess() {
    Assert.areEqual(
      'Multi_Level_Account_Approval_Process',
      AccountApprovalEmailHandler.APPROVAL_PROCESS,
      'only this process can be decided by email'
    );
  }

  // ------------------------------------------------------------------ handler: senderFor

  @IsTest
  static void senderForPicksActorOrTheOnlySenderOrNull() {
    User a1 = user(APPR1);
    User a2 = user(APPR2);
    User a3 = user(APPR3);

    Assert.areEqual(
      a2.Id,
      AccountApprovalEmailHandler.senderFor(
          fakeItem(a2.Id),
          new List<User>{ a1, a2 }
        )
        .Id,
      'the actor wins among several'
    );
    Assert.areEqual(
      a1.Id,
      AccountApprovalEmailHandler.senderFor(
          fakeItem(a3.Id),
          new List<User>{ a1 }
        )
        .Id,
      'the only sender (queue member / delegate)'
    );
    Assert.isNull(
      AccountApprovalEmailHandler.senderFor(
        fakeItem(a3.Id),
        new List<User>{ a1, a2 }
      ),
      'ambiguous: several senders, none is the actor'
    );
  }

  @IsTest
  static void sharedEmailAddressIsRefusedWhenNoneIsTheApprover() {
    Account a = byName('AAE Full Account');
    Id approverId = user(APPR1).Id;
    System.runAs(new User(Id = UserInfo.getUserId())) {
      User s1 = newUser(
        profileId('PGP Minimum Access Profile'),
        'aae.sh1@acc21test.invalid',
        'aaesh1',
        'Sam',
        'Shared One'
      );
      User s2 = newUser(
        profileId('PGP Minimum Access Profile'),
        'aae.sh2@acc21test.invalid',
        'aaesh2',
        'Sue',
        'Shared Two'
      );
      s1.Email = SHARED_EMAIL;
      s2.Email = SHARED_EMAIL;
      insert new List<User>{ s1, s2 };
      Id psId = [
        SELECT Id
        FROM PermissionSet
        WHERE Name = 'Account_Field_Access'
        LIMIT 1
      ]
      .Id;
      insert new List<PermissionSetAssignment>{
        new PermissionSetAssignment(AssigneeId = s1.Id, PermissionSetId = psId),
        new PermissionSetAssignment(AssigneeId = s2.Id, PermissionSetId = psId)
      };
    }
    AccountApprovalEmailHandler.testWorkitem = fakeItem(approverId);

    Test.startTest();
    Messaging.InboundEmailResult r = send(
      inbound('APPROVE [AA-' + a.Id + ']', 'APPROVED', SHARED_EMAIL)
    );
    Test.stopTest();

    Assert.isFalse(r.success, 'ambiguous sender refused');
    Assert.isTrue(
      r.message.contains(
        'More than one active Salesforce user has the email address'
      ),
      r.message
    );
  }

  // ------------------------------------------------------------------ handler: negatives

  @IsTest
  static void unrecognisedEmailIsRefused() {
    Messaging.InboundEmailResult r = send(
      inbound('Hello', 'Thanks', user(APPR1).Email)
    );
    Assert.isFalse(r.success, 'unrecognised');
    Assert.isTrue(r.message.contains('not recognised'), r.message);

    Id accId = byName('AAE Full Account').Id;
    Assert.isFalse(
      send(inbound('Hello [AA-' + accId + ']', 'Thanks', user(APPR1).Email))
        .success,
      'reference but no action'
    );
    Assert.isFalse(
      send(inbound('APPROVE', 'APPROVED', user(APPR1).Email)).success,
      'action but no reference'
    );
  }

  @IsTest
  static void unknownSenderIsRefused() {
    Id accId = byName('AAE Full Account').Id;
    Messaging.InboundEmailResult r = send(
      inbound(
        'APPROVE [AA-' + accId + ']',
        'APPROVED',
        'nobody.' + System.now().getTime() + '@example.com'
      )
    );
    Assert.isFalse(r.success, 'unknown sender');
    Assert.isTrue(r.message.contains('No active Salesforce user'), r.message);
  }

  @IsTest
  static void missingAccountIsRefused() {
    Account a = new Account(
      Name = 'AAE Gone',
      Country__c = 'IN',
      RecordTypeId = rtId('Branch')
    );
    insert a;
    Id goneId = a.Id;
    delete a;
    Messaging.InboundEmailResult r = send(
      inbound('APPROVE [AA-' + goneId + ']', 'APPROVED', user(APPR1).Email)
    );
    Assert.isFalse(r.success, 'deleted account');
    Assert.isTrue(r.message.contains('could not be found'), r.message);
  }

  @IsTest
  static void accountWithoutPendingRequestIsRefused() {
    Id accId = byName('AAE Full Account').Id;
    Messaging.InboundEmailResult r = send(
      inbound('APPROVE [AA-' + accId + ']', 'APPROVED', user(APPR1).Email)
    );
    Assert.isFalse(r.success, 'no pending approval');
    Assert.isTrue(r.message.contains('no pending approval request'), r.message);
  }

  @IsTest
  static void fakeWorkitemReachesTheApprovalEngineAndFailsCleanly() {
    Account a = byName('AAE Full Account');
    User ap = user(APPR1);
    AccountApprovalEmailHandler.testWorkitem = fakeItem(ap.Id);
    Messaging.InboundEmailResult r = send(
      inbound(
        'REJECT [AA-' + a.Id + ']',
        'REJECTED\nComments: price too low',
        ap.Email
      )
    );
    Assert.isFalse(r.success, 'a fake work item cannot be processed');
    Assert.isTrue(r.message.contains('could not'), r.message);

    Test.startTest();
    AccountApprovalEmailHandler.recordDecision(
      a,
      'Reject',
      ap,
      'price too low'
    );
    AccountApprovalEmailHandler.recordDecision(a, 'Approve', ap, '');
    Assert.areEqual(
      2,
      Limits.getEmailInvocations(),
      'a confirmation email was sent for each recorded decision'
    );
    Test.stopTest();
  }

  // ------------------------------------------------------------------ handler: real approvals

  @IsTest
  static void senderWhoIsNotTheApproverIsRefused() {
    Account a = pendingAccount();
    Test.startTest();
    submit(a.Id);
    Messaging.InboundEmailResult r = send(
      inbound('APPROVE [AA-' + a.Id + ']', 'APPROVED', user(OTHER).Email)
    );
    Test.stopTest();

    Assert.isFalse(r.success, 'not the approver');
    Assert.isTrue(r.message.contains('no pending approval request'), r.message);
    Assert.areEqual(
      1,
      pendingCount(a.Id),
      'request still pending, nothing decided'
    );
  }

  @IsTest
  static void approverApprovesByEmailAndCommentNamesTheSender() {
    Account a = pendingAccount();
    User ap = user(APPR1);
    Messaging.InboundEmailResult r;
    Test.startTest();
    submit(a.Id);
    System.runAs(ap) {
      r = send(
        inbound(
          'RE: APPROVE [AA-' + a.Id + '] ' + a.Name,
          'APPROVED\nComments: ok for MOQ 2\n\nIMPORTANT: Press Send',
          ap.Email
        )
      );
    }
    Test.stopTest();

    Assert.isTrue(r.success, 'approved by email: ' + r.message);
    String c = stepComment(a.Id, 'Approved');
    Assert.isTrue(c.contains('ok for MOQ 2'), 'comment kept: ' + c);
    Assert.isTrue(
      c.contains('(by email from ' + ap.Name + ')'),
      'sender recorded: ' + c
    );
  }

  @IsTest
  static void delegateApprovesByEmail() {
    Account a = pendingAccount();
    User del = user(DELEGATE);
    Messaging.InboundEmailResult r;
    Test.startTest();
    submit(a.Id);
    System.runAs(del) {
      r = send(inbound('APPROVE [AA-' + a.Id + ']', 'APPROVED', del.Email));
    }
    Test.stopTest();

    Assert.isTrue(r.success, 'delegate may decide: ' + r.message);
    Assert.isTrue(
      stepComment(a.Id, 'Approved')
        .contains('(by email from ' + del.Name + ')'),
      'delegate recorded'
    );
  }

  @IsTest
  static void alreadyDecidedRequestIsRefusedTheSecondTime() {
    Account a = pendingAccount();
    User ap = user(APPR1);
    Messaging.InboundEmailResult first;
    Messaging.InboundEmailResult second;
    Test.startTest();
    submit(a.Id);
    System.runAs(ap) {
      first = send(
        inbound(
          'REJECT [AA-' + a.Id + ']',
          'REJECTED\nComments: not now',
          ap.Email
        )
      );
      second = send(inbound('APPROVE [AA-' + a.Id + ']', 'APPROVED', ap.Email));
    }
    Test.stopTest();

    Assert.isTrue(first.success, 'reject by email: ' + first.message);
    Assert.isTrue(
      stepComment(a.Id, 'Rejected').contains('(by email from ' + ap.Name + ')'),
      'reject recorded'
    );
    Assert.isFalse(second.success, 'already decided');
    Assert.isTrue(
      second.message.contains('no pending approval request'),
      second.message
    );
    Assert.areEqual(
      'Rejected',
      [SELECT Status FROM ProcessInstance WHERE TargetObjectId = :a.Id].Status,
      'stays rejected'
    );
  }

  // ------------------------------------------------------------------ acc-30: extracted row builders

  // acc-30 regression: getSalesRecommendation() keeps its order and content after paymentTermRows() /
  // creditLimitRows() were extracted: sales value, Payment Terms rows, credit rows, comments
  @IsTest
  static void salesRecommendationIsSalesValueThenTermsThenCreditThenComments() {
    Account full = byName('AAE Full Account');
    skipCreditFlows();
    insert area(full.Id, picklistValues(Sales_Area__c.Sales_Org__c)[0], picklistValues(Sales_Area__c.Distribution_Channel__c)[0], picklistValues(Sales_Area__c.Division__c)[0], '0001', 'CIF', 'Pune');
    insert new Company_Code_Detail__c(Account__c = full.Id, Company_Code__c = '1100', Payment_Terms__c = '0002');
    insert new List<Credit_Management_Detail__c>{
      creditDetail(full.Id, '0000', 12000.5),
      creditDetail(full.Id, '1100', 300)
    };

    AccountApprovalEmailController c = ctl(full.Id);
    List<AccountApprovalEmailController.Row> s = c.getSalesRecommendation();
    List<AccountApprovalEmailController.Row> terms = ctl(full.Id).paymentTermRows();
    List<AccountApprovalEmailController.Row> credit = ctl(full.Id).creditLimitRows();

    Assert.areEqual(2, terms.size(), 'one Sales Area and one Company Code row');
    Assert.areEqual(3, credit.size(), 'requested limit and two SAP limits');
    Assert.areEqual(2 + terms.size() + credit.size(), s.size(), 'sales value + terms + credit + comments');
    Assert.areEqual('Estimated Annual Sales Value', s[0].label, 'no change summary: sales value first');
    Assert.areEqual('USD 2,500,000', s[0].value, 'sales value');
    for (Integer i = 0; i < terms.size(); i++) {
      Assert.areEqual(terms[i].label, s[1 + i].label, 'terms row label ' + i);
      Assert.areEqual(terms[i].value, s[1 + i].value, 'terms row value ' + i);
    }
    for (Integer i = 0; i < credit.size(); i++) {
      Integer at = 1 + terms.size() + i;
      Assert.areEqual(credit[i].label, s[at].label, 'credit row label ' + i);
      Assert.areEqual(credit[i].value, s[at].value, 'credit row value ' + i);
    }
    Assert.areEqual('Additional Comments', s[s.size() - 1].label, 'comments last');
    Assert.areEqual('Strong repeat customer', s[s.size() - 1].value, 'comments value');
  }

  @IsTest
  static void paymentTermRowsListSalesAreasThenCompanyCodes() {
    Account full = byName('AAE Full Account');
    String org = picklistValues(Sales_Area__c.Sales_Org__c)[0];
    String ch = picklistValues(Sales_Area__c.Distribution_Channel__c)[0];
    String div = picklistValues(Sales_Area__c.Division__c)[0];
    insert area(full.Id, org, ch, div, '0001', 'CIF', 'Pune');
    insert new Company_Code_Detail__c(Account__c = full.Id, Company_Code__c = '1100', Payment_Terms__c = '0002');

    List<AccountApprovalEmailController.Row> rows = ctl(full.Id).paymentTermRows();

    Assert.areEqual(2, rows.size(), 'one row per Sales Area and Company Code');
    Assert.areEqual(areaLabel(org, ch, div) + ' - Payment Terms', rows[0].label, 'Sales Area label');
    Assert.areEqual(label(Sales_Area__c.Payment_Terms__c, '0001'), rows[0].value, 'Sales Area terms by label');
    Assert.areEqual(
      'Company Code ' + label(Company_Code_Detail__c.Company_Code__c, '1100') + ' - Payment Terms',
      rows[1].label,
      'Company Code label'
    );
    Assert.areEqual(label(Company_Code_Detail__c.Payment_Terms__c, '0002'), rows[1].value, 'Company Code terms by label');
  }

  @IsTest
  static void paymentTermRowsAreEmptyWithoutSalesAreasOrCompanyCodes() {
    Account empty = byName('AAE Empty Account');

    Assert.isTrue(ctl(empty.Id).paymentTermRows().isEmpty(), 'no rows');
  }

  @IsTest
  static void creditLimitRowsStartWithRequestedLimitThenOnePerDefinedSegment() {
    Account full = byName('AAE Full Account');
    skipCreditFlows();
    insert new List<Credit_Management_Detail__c>{
      creditDetail(full.Id, '1100', 300),
      creditDetail(full.Id, '0000', 12000.5),
      creditDetail(full.Id, '0001', null)
    };

    List<AccountApprovalEmailController.Row> rows = ctl(full.Id).creditLimitRows();

    Assert.areEqual(3, rows.size(), 'requested limit and the two defined segments');
    Assert.areEqual('Requested credit limit', rows[0].label, 'requested first');
    Assert.areEqual(full.CurrencyIsoCode + ' 75,000.50', rows[0].value, 'requested limit with currency');
    Assert.areEqual(creditRowLabel('0000'), rows[1].label, 'segment order by segment value');
    Assert.areEqual('12,000.50', rows[1].value, 'limit formatted');
    Assert.areEqual(creditRowLabel('1100'), rows[2].label, 'second segment');
    Assert.areEqual('300.00', rows[2].value, 'second limit formatted');
  }

  @IsTest
  static void creditLimitRowsForAccountWithoutLimitsIsOneDashRow() {
    Account empty = byName('AAE Empty Account');

    List<AccountApprovalEmailController.Row> rows = ctl(empty.Id).creditLimitRows();

    Assert.areEqual(1, rows.size(), 'only the requested limit row');
    Assert.areEqual('Requested credit limit', rows[0].label, 'label');
    Assert.areEqual('-', rows[0].value, 'blank requested limit is a dash');
  }

  @IsTest
  static void fmtIsPublicAndFormatsWithSeparators() {
    Assert.areEqual('1,234,567.50', AccountApprovalEmailController.fmt(1234567.5, 2), 'thousands separators');
    Assert.areEqual('-1,234.50', AccountApprovalEmailController.fmt(-1234.5, 2), 'negative');
    Assert.areEqual('1', AccountApprovalEmailController.fmt(0.5, 0), 'half up, no decimals');
    Assert.areEqual('0.00', AccountApprovalEmailController.fmt(0, 2), 'zero');
    Assert.isNull(AccountApprovalEmailController.fmt(null, 2), 'null stays null');
  }
}