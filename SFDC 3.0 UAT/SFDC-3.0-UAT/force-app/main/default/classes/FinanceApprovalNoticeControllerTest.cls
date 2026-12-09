/**
 * Account UFRS-30: FinanceApprovalNoticeController (data for the "Credit approved by Finance" email component)
 * and the CMD_Finance_Approval_Notice template / FinanceApprovalNotice component, rendered through
 * Messaging.renderStoredEmailTemplate (PageReference.getContent() is not allowed in tests).
 *
 * The Credit Management Detail approval flow is switched off org-wide in @TestSetup (an insert would start it).
 * The render test runs as a sales user holding Credit_Management_Detail_Field_Access (Apex access to the controller).
 */
@IsTest
private class FinanceApprovalNoticeControllerTest {
  private static final String SALES = 'fnc.sales@acc30fn.invalid';

  private static Integer seq = 0;

  @TestSetup
  static void setup() {
    System.runAs(new User(Id = UserInfo.getUserId())) {
      User sales = new User(
        ProfileId = [SELECT Id FROM Profile WHERE Name = 'PGP Minimum Access Profile' LIMIT 1].Id,
        Username = SALES,
        Email = SALES,
        LastName = 'FinNotice',
        Alias = 'fncsal',
        TimeZoneSidKey = 'GMT',
        LocaleSidKey = 'en_US',
        EmailEncodingKey = 'UTF-8',
        LanguageLocaleKey = 'en_US'
      );
      insert sales;
      List<PermissionSetAssignment> assignments = new List<PermissionSetAssignment>();
      for (PermissionSet ps : [
        SELECT Id
        FROM PermissionSet
        WHERE Name IN ('Account_Field_Access', 'Credit_Management_Detail_Field_Access', 'Sales_Area_Field_Access', 'Company_Code_Detail_Field_Access')
      ]) {
        assignments.add(new PermissionSetAssignment(AssigneeId = sales.Id, PermissionSetId = ps.Id));
      }
      insert assignments;
    }
    insert new Flow_On_Off_Settings__c(
      SetupOwnerId = UserInfo.getOrganizationId(),
      Skip_Credit_Management_Flows__c = true
    );
  }

  // ------------------------------------------------------------------ getters

  // AC: every approved-credit value is shown, picklists by label, number with currency, date as "20 Nov 2026"
  @IsTest
  static void gettersShowTheApprovedCreditRecord() {
    Account acc = insertAccount('FNC Full Account', '5800001');
    Credit_Management_Detail__c cmd = fullCmd(acc.Id);
    insert cmd;

    FinanceApprovalNoticeController c = ctl(cmd.Id);

    Assert.areEqual(acc.Id, c.getAccountId(), 'account id');
    Assert.areEqual('FNC Full Account', c.getAccountName(), 'account name');
    Assert.areEqual('5800001', c.getSapCustomer(), 'SAP customer number');
    Assert.areEqual(label(Credit_Management_Detail__c.Credit_Segment__c, '0000'), c.getCreditSegment(), 'segment label');
    Assert.areEqual(cmdCurrency(cmd.Id) + ' 1,250,000.00', c.getCreditLimit(), 'limit with currency and separators');
    Assert.areEqual(label(Credit_Management_Detail__c.Credit_Group__c, '1'), c.getCreditGroup(), 'group label');
    Assert.areEqual(label(Credit_Management_Detail__c.Risk_Class__c, 'A'), c.getRiskClass(), 'risk class label');
    Assert.areEqual('742', c.getScore(), 'score');
    Assert.areEqual('20 Nov 2026', c.getValidTo(), 'valid to in d MMM yyyy');
    Assert.areEqual('Yes', c.getCreditBlock(), 'credit block checked');
    Assert.areEqual(label(Credit_Management_Detail__c.Check_Rule__c, '01'), c.getCheckRule(), 'check rule label');
    Assert.areEqual(label(Credit_Management_Detail__c.Rules__c, 'B2B-EXIST'), c.getRules(), 'rules label');
  }

  // AC: blank values show "-", an unchecked Credit Block shows "No"
  @IsTest
  static void blankValuesShowDashAndCreditBlockNo() {
    Account acc = insertAccount('FNC Blank Account', null);
    Credit_Management_Detail__c cmd = new Credit_Management_Detail__c(
      Account__c = acc.Id,
      Credit_Segment__c = '0000'
    );
    insert cmd;

    FinanceApprovalNoticeController c = ctl(cmd.Id);

    Assert.areEqual('-', c.getSapCustomer(), 'no SAP number yet');
    Assert.areEqual('-', c.getCreditLimit(), 'no limit');
    Assert.areEqual('-', c.getCreditGroup(), 'no group');
    Assert.areEqual('-', c.getRiskClass(), 'no risk class');
    Assert.areEqual('-', c.getScore(), 'no score');
    Assert.areEqual('-', c.getValidTo(), 'no validity');
    Assert.areEqual('No', c.getCreditBlock(), 'credit block unchecked');
    Assert.areEqual('-', c.getCheckRule(), 'no check rule');
    Assert.areEqual('-', c.getRules(), 'no rules');
    Assert.areEqual(label(Credit_Management_Detail__c.Credit_Segment__c, '0000'), c.getCreditSegment(), 'segment is still shown');
  }

  // a whitespace-only score is shown as "-"
  @IsTest
  static void whitespaceScoreShowsDash() {
    Account acc = insertAccount('FNC Space Account', null);
    Credit_Management_Detail__c cmd = new Credit_Management_Detail__c(
      Account__c = acc.Id,
      Credit_Segment__c = '0000',
      Score__c = '   '
    );
    insert cmd;

    Assert.areEqual('-', ctl(cmd.Id).getScore(), 'whitespace score is a dash');
  }

  @IsTest
  static void zeroLimitIsShownNotDashed() {
    Account acc = insertAccount('FNC Zero Account', null);
    Credit_Management_Detail__c cmd = new Credit_Management_Detail__c(
      Account__c = acc.Id,
      Credit_Segment__c = '0000',
      Limit_Defined__c = 0
    );
    insert cmd;

    Assert.areEqual(cmdCurrency(cmd.Id) + ' 0.00', ctl(cmd.Id).getCreditLimit(), 'a zero limit is a defined limit');
  }

  // AC: date format is fixed English, independent of the user locale
  @IsTest
  static void formatDateIsFixedEnglishFormat() {
    Assert.areEqual('20 Nov 2026', FinanceApprovalNoticeController.formatDate(Date.newInstance(2026, 11, 20)), 'two-digit day');
    Assert.areEqual('5 Jan 2026', FinanceApprovalNoticeController.formatDate(Date.newInstance(2026, 1, 5)), 'single-digit day has no padding');
    Assert.areEqual('-', FinanceApprovalNoticeController.formatDate(null), 'null date');
  }

  @IsTest
  static void approvalDateIsToday() {
    Assert.areEqual(
      FinanceApprovalNoticeController.formatDate(Date.today()),
      new FinanceApprovalNoticeController().getApprovalDate(),
      'approval date is the generation date'
    );
  }

  // ------------------------------------------------------------------ account rows (shared builders)

  // Payment Terms rows: Sales Areas first, then Company Codes; credit rows: requested limit, then SAP limits
  @IsTest
  static void rowsComeFromTheAccountApprovalBuilders() {
    Account acc = insertAccount('FNC Rows Account', null);
    acc.Line_of_Credit_Requested__c = 75000.5;
    update acc;
    insert new Sales_Area__c(
      Account__c = acc.Id,
      Sales_Org__c = first(Sales_Area__c.Sales_Org__c),
      Distribution_Channel__c = first(Sales_Area__c.Distribution_Channel__c),
      Division__c = first(Sales_Area__c.Division__c),
      Payment_Terms__c = '0001',
      Inco_Terms__c = 'CIF',
      Incoterm_Location__c = 'Pune'
    );
    insert new Company_Code_Detail__c(Account__c = acc.Id, Company_Code__c = '1100', Payment_Terms__c = '0002');
    Credit_Management_Detail__c cmd = fullCmd(acc.Id);
    insert new List<Credit_Management_Detail__c>{
      cmd,
      new Credit_Management_Detail__c(Account__c = acc.Id, Credit_Segment__c = '1100', Limit_Defined__c = 500),
      new Credit_Management_Detail__c(Account__c = acc.Id, Credit_Segment__c = '0001')
    };

    FinanceApprovalNoticeController c = ctl(cmd.Id);
    List<AccountApprovalEmailController.Row> terms = c.getPaymentTermRows();
    List<AccountApprovalEmailController.Row> limits = c.getCreditLimitRows();

    Assert.areEqual(2, terms.size(), 'one Sales Area row and one Company Code row');
    Assert.isTrue(terms[0].label.startsWith('Sales Area '), 'Sales Area row first: ' + terms[0].label);
    Assert.isTrue(terms[0].label.endsWith(' - Payment Terms'), 'Sales Area row label: ' + terms[0].label);
    Assert.areEqual(label(Sales_Area__c.Payment_Terms__c, '0001'), terms[0].value, 'Sales Area terms by label');
    Assert.areEqual(
      'Company Code ' + label(Company_Code_Detail__c.Company_Code__c, '1100') + ' - Payment Terms',
      terms[1].label,
      'Company Code row label'
    );
    Assert.areEqual(label(Company_Code_Detail__c.Payment_Terms__c, '0002'), terms[1].value, 'Company Code terms by label');

    Assert.areEqual(2, limits.size(), 'requested limit and the other segment with a defined limit (approved one left out)');
    Assert.areEqual('Requested credit limit', limits[0].label, 'requested limit first');
    Assert.areEqual(accountCurrency(acc.Id) + ' 75,000.50', limits[0].value, 'requested limit with currency');
    Assert.areEqual(
      'SAP credit limit (' + label(Credit_Management_Detail__c.Credit_Segment__c, '1100') + ')',
      limits[1].label,
      'segment 1100 (approved segment 0000 not repeated)'
    );
    Assert.areEqual('500.00', limits[1].value, 'other limit formatted');
    AccountApprovalEmailController approvalEmail = new AccountApprovalEmailController();
    approvalEmail.accountId = acc.Id;
    Assert.areEqual(3, approvalEmail.creditLimitRows().size(), 'the approval email still lists every segment');
  }

  // an account without terms or limits: no Payment Terms rows, a dash for the requested limit
  @IsTest
  static void accountWithoutTermsOrLimitsHasEmptyTermsAndDashLimit() {
    Account acc = insertAccount('FNC Bare Account', null);
    Credit_Management_Detail__c cmd = new Credit_Management_Detail__c(Account__c = acc.Id, Credit_Segment__c = '0000');
    insert cmd;

    FinanceApprovalNoticeController c = ctl(cmd.Id);

    Assert.isTrue(c.getPaymentTermRows().isEmpty(), 'no Payment Terms rows');
    List<AccountApprovalEmailController.Row> limits = c.getCreditLimitRows();
    Assert.areEqual(1, limits.size(), 'only the requested limit row (no defined SAP limits)');
    Assert.areEqual('Requested credit limit', limits[0].label, 'label');
    Assert.areEqual('-', limits[0].value, 'no requested limit');
  }

  // ------------------------------------------------------------------ bad input never throws

  @IsTest
  static void nullCmdIdNeverThrows() {
    assertEmpty(new FinanceApprovalNoticeController());
  }

  @IsTest
  static void unknownCmdIdNeverThrows() {
    FinanceApprovalNoticeController c = new FinanceApprovalNoticeController();
    c.cmdId = (Id) (Credit_Management_Detail__c.SObjectType.getDescribe().getKeyPrefix() + '000000000001AAA');
    assertEmpty(c);
  }

  // ------------------------------------------------------------------ template render

  // AC: the template renders for a Credit Management Detail: subject carries the account, body the Finance badge
  // and the approved values; rendered as a non-admin user holding Credit_Management_Detail_Field_Access
  @IsTest
  static void templateRendersForANonAdminUser() {
    Id salesId = [SELECT Id FROM User WHERE Username = :SALES LIMIT 1].Id;
    Account acc = insertAccount('FNC Render Account', '5800002');
    acc.OwnerId = salesId;
    update acc;
    Credit_Management_Detail__c cmd = fullCmd(acc.Id);
    cmd.OwnerId = salesId;
    insert cmd;
    String expectedLimit = cmdCurrency(cmd.Id) + ' 1,250,000.00';
    Id templateId = [SELECT Id FROM EmailTemplate WHERE DeveloperName = 'CMD_Finance_Approval_Notice' LIMIT 1].Id;

    Messaging.SingleEmailMessage rendered;
    System.runAs(new User(Id = salesId)) {
      rendered = Messaging.renderStoredEmailTemplate(templateId, salesId, cmd.Id);
    }

    Assert.isTrue(rendered.getSubject().contains('FNC Render Account'), 'subject carries the account: ' + rendered.getSubject());
    String html = rendered.getHtmlBody();
    Assert.isTrue(html.contains('Approved by Finance'), 'body carries the Finance badge');
    Assert.isTrue(html.contains('FNC Render Account'), 'body carries the account name');
    Assert.isTrue(html.contains('5800002'), 'body carries the SAP customer number');
    Assert.isTrue(html.contains(expectedLimit), 'body carries the approved credit limit: ' + expectedLimit);
    Assert.isTrue(html.contains('20 Nov 2026'), 'body carries the formatted validity date');
    Assert.isTrue(rendered.getPlainTextBody().contains('FNC Render Account'), 'plain text names the account');
  }

  // ------------------------------------------------------------------ helpers

  private static void assertEmpty(FinanceApprovalNoticeController c) {
    Assert.isNull(c.getAccountId(), 'no account id');
    Assert.isNull(c.getAccountName(), 'no account name');
    Assert.areEqual('-', c.getSapCustomer(), 'sap customer');
    Assert.areEqual('-', c.getCreditSegment(), 'segment');
    Assert.areEqual('-', c.getCreditLimit(), 'limit');
    Assert.areEqual('-', c.getCreditGroup(), 'group');
    Assert.areEqual('-', c.getRiskClass(), 'risk class');
    Assert.areEqual('-', c.getScore(), 'score');
    Assert.areEqual('-', c.getValidTo(), 'valid to');
    Assert.areEqual('No', c.getCreditBlock(), 'credit block');
    Assert.areEqual('-', c.getCheckRule(), 'check rule');
    Assert.areEqual('-', c.getRules(), 'rules');
    Assert.isTrue(c.getPaymentTermRows().isEmpty(), 'no payment term rows');
    Assert.isTrue(c.getCreditLimitRows().isEmpty(), 'no credit limit rows');
  }

  private static FinanceApprovalNoticeController ctl(Id cmdId) {
    FinanceApprovalNoticeController c = new FinanceApprovalNoticeController();
    c.cmdId = cmdId;
    return c;
  }

  private static Account insertAccount(String name, String accountNumber) {
    seq++;
    Account acc = new Account(
      Name = name,
      RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Branch').getRecordTypeId(),
      Country__c = 'IN',
      Accout_Status__c = 'Prospect',
      AccountNumber = accountNumber
    );
    insert acc;
    return acc;
  }

  private static Credit_Management_Detail__c fullCmd(Id accId) {
    return new Credit_Management_Detail__c(
      Account__c = accId,
      Credit_Segment__c = '0000',
      Limit_Defined__c = 1250000,
      Credit_Group__c = '1',
      Risk_Class__c = 'A',
      Score__c = '742',
      Valid_To__c = Date.newInstance(2026, 11, 20),
      Credit_Block__c = true,
      Check_Rule__c = '01',
      Rules__c = 'B2B-EXIST'
    );
  }

  private static String cmdCurrency(Id cmdId) {
    return (String) [SELECT CurrencyIsoCode FROM Credit_Management_Detail__c WHERE Id = :cmdId][0].get('CurrencyIsoCode');
  }

  private static String accountCurrency(Id accId) {
    return (String) [SELECT CurrencyIsoCode FROM Account WHERE Id = :accId][0].get('CurrencyIsoCode');
  }

  private static String label(Schema.SObjectField f, String value) {
    for (Schema.PicklistEntry e : f.getDescribe().getPicklistValues()) {
      if (e.getValue() == value) {
        return e.getLabel();
      }
    }
    return null;
  }

  private static String first(Schema.SObjectField f) {
    for (Schema.PicklistEntry e : f.getDescribe().getPicklistValues()) {
      if (e.isActive()) {
        return e.getValue();
      }
    }
    return null;
  }
}