/**
 * Account UFRS-22: SalesRecommendationNotifier (invocable queued by the Account_After_Save_Sales_Recommendation flow when a
 * US / Canada Sold-To Branch account is Approved for the first time and has no SAP number): the gate, the finance queue
 * lookup (User Matrix + Queue), the email and its attachments, and the flow / approval engine wiring.
 *
 * Messaging.sendEmail results cannot be read back and the Queueable runs at Test.stopTest() (its email count is not visible
 * to the test), so:
 *  - email COUNTS are measured by filling the Queueable limit first: notify() then runs the same work inline (its documented
 *    fallback) and Limits.getEmailInvocations() moves; see sendInline().
 *  - recipients are proven by isolation: an invalid address in the To / CC list makes sendEmail report a failure that the
 *    notifier writes to Error_Log__c against the account (only possible if that address was really put on the message).
 *  - the flow / approval engine path is proven by the AsyncApexJob row plus the "no finance queue configured" Error_Log__c
 *    the job writes for the account (no User Matrix row exists in a test, so the job ends there after passing the gate).
 * The notifier sends only for accounts with EXACTLY ONE Approved ProcessInstance. ProcessInstance cannot be inserted, so
 * approvedCountOverride feeds the count (an id missing from the map counts as 0); sendInline() puts 1 for every id unless the
 * test set its own override. The real approval-engine tests use the real count.
 * Only ContentVersion__c W-9 / ST-3 / Credit Application files are attached; every other type (or none) is ignored.
 * Approvals use many governor limits: accounts are inserted before startTest.
 */
@IsTest
private class SalesRecommendationNotifierTest {
  private static final String CLASS_NAME = 'SalesRecommendationNotifier';
  private static final String MATRIX_PROCESS = 'Sales Recommendation - Finance';
  private static final String NO_QUEUE_MSG = 'No finance queue email or active member found';
  private static final String NO_APPROVAL_MSG = 'Sales Recommendation not sent: no Approved approval request found';

  private static final String OWNER = 'srn.owner@acc22srn.invalid';
  private static final String OWNER_OFF = 'srn.ownoff@acc22srn.invalid';
  private static final String APPR1 = 'srn.appr1@acc22srn.invalid';
  private static final String APPR2 = 'srn.appr2@acc22srn.invalid';
  private static final String APPR3 = 'srn.appr3@acc22srn.invalid';
  private static final String MEMBER = 'srn.member@acc22srn.invalid';
  private static final String MEMBER_OFF = 'srn.memberoff@acc22srn.invalid';
  private static final String SALES = 'srn.sales@acc22srn.invalid';
  private static final String NO_ACCESS = 'srn.noacc@acc22srn.invalid';

  private static final String Q_EMAIL = 'SRN_Email_Queue'; // has an email address
  private static final String Q_MEMBERS = 'SRN_Members_Queue'; // no email, one active + one inactive member
  private static final String Q_EMPTY = 'SRN_Empty_Queue'; // no email, no members
  private static final String Q_INACTIVE_ONLY = 'SRN_Inactive_Only_Queue'; // no email, inactive member only
  private static final String Q_EMAIL_ADDRESS = 'finance.us@acc22srn.invalid';

  private static final String CSR_NAME = 'Rekha Patel';
  private static final String CSR_EMAIL = 'csr.rekha@acc22srn.invalid';
  private static final String SUBMITTED = 'Submitted For Approval';

  private static Integer seq = 0;

  /** Does nothing: only used to fill the Queueable limit so notify() takes its inline path. */
  private class Filler implements Queueable {
    public void execute(QueueableContext context) {
    }
  }

  @TestSetup
  static void setup() {
    System.runAs(new User(Id = UserInfo.getUserId())) {
      Id admin = profileId('System Administrator');
      insert new List<User>{
        newUser(admin, OWNER, 'srnown', 'SrnOwner'),
        newUser(admin, OWNER_OFF, 'srnowf', 'SrnOwnerOff'),
        newUser(admin, APPR1, 'srnap1', 'SrnApprOne'),
        newUser(admin, APPR2, 'srnap2', 'SrnApprTwo'),
        newUser(admin, APPR3, 'srnap3', 'SrnApprThree'),
        newUser(admin, MEMBER, 'srnmem', 'SrnMember'),
        newUser(admin, MEMBER_OFF, 'srnmof', 'SrnMemberOff'),
        newUser(profileId('PGP Minimum Access Profile'), SALES, 'srnsal', 'SrnSales'),
        newUser(profileId('Minimum Access - Salesforce'), NO_ACCESS, 'srnnoa', 'SrnNoAccess')
      };
      insert new PermissionSetAssignment(
        AssigneeId = userId(SALES),
        PermissionSetId = [SELECT Id FROM PermissionSet WHERE Name = 'Account_Field_Access' LIMIT 1].Id
      );
      insert new List<Group>{
        new Group(Name = 'SRN Email Queue', DeveloperName = Q_EMAIL, Type = 'Queue', Email = Q_EMAIL_ADDRESS),
        new Group(Name = 'SRN Members Queue', DeveloperName = Q_MEMBERS, Type = 'Queue'),
        new Group(Name = 'SRN Empty Queue', DeveloperName = Q_EMPTY, Type = 'Queue'),
        new Group(Name = 'SRN Inactive Only Queue', DeveloperName = Q_INACTIVE_ONLY, Type = 'Queue')
      };
      insert new List<GroupMember>{
        new GroupMember(GroupId = groupId(Q_MEMBERS), UserOrGroupId = userId(MEMBER)),
        new GroupMember(GroupId = groupId(Q_MEMBERS), UserOrGroupId = userId(MEMBER_OFF)),
        new GroupMember(GroupId = groupId(Q_INACTIVE_ONLY), UserOrGroupId = userId(MEMBER_OFF))
      };
      // deactivated after joining the queues (a user is added to a queue while active)
      update new User(Id = userId(MEMBER_OFF), IsActive = false);
    }
  }

  // ------------------------------------------------------------------ helpers

  private static Id profileId(String name) {
    return [SELECT Id FROM Profile WHERE Name = :name LIMIT 1].Id;
  }

  private static Id userId(String username) {
    return [SELECT Id FROM User WHERE Username = :username LIMIT 1].Id;
  }

  private static Id groupId(String devName) {
    return [SELECT Id FROM Group WHERE DeveloperName = :devName AND Type = 'Queue' LIMIT 1].Id;
  }

  private static Id rtId(String devName) {
    return Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get(devName).getRecordTypeId();
  }

  private static User newUser(Id profId, String username, String alias, String last) {
    return new User(
      ProfileId = profId,
      Username = username,
      Email = username,
      FirstName = 'Srn',
      LastName = last,
      Alias = alias,
      TimeZoneSidKey = 'GMT',
      LocaleSidKey = 'en_US',
      EmailEncodingKey = 'UTF-8',
      LanguageLocaleKey = 'en_US'
    );
  }

  private static Account newAccount(String country, String rt, String pfg, String accountNumber, String csr) {
    seq++;
    return new Account(
      Name = 'SRN Account ' + seq,
      RecordTypeId = rtId(rt),
      Country__c = country,
      Partner_Function_Grouping__c = pfg,
      AccountNumber = accountNumber,
      CSR__c = csr,
      Accout_Status__c = 'Prospect'
    );
  }

  /** The account the feature is for: US Branch, Sold-To, no SAP number, owned by the OWNER user. */
  private static Account insertUsAccount() {
    Account a = newAccount('US', 'Branch', 'BP01', null, CSR_NAME);
    a.OwnerId = userId(OWNER);
    insert a;
    return a;
  }

  private static Account insertAccount(String country, String rt, String pfg, String accountNumber) {
    Account a = newAccount(country, rt, pfg, accountNumber, CSR_NAME);
    insert a;
    return a;
  }

  /** In-memory account for the pure gate (RecordType is a relationship, so it is built from JSON). */
  private static Account memAccount(String country, String rtDevName, String pfg, String accountNumber) {
    Map<String, Object> m = new Map<String, Object>{
      'attributes' => new Map<String, Object>{ 'type' => 'Account' },
      'Country__c' => country,
      'Partner_Function_Grouping__c' => pfg,
      'AccountNumber' => accountNumber
    };
    if (rtDevName != null) {
      m.put(
        'RecordType',
        new Map<String, Object>{
          'attributes' => new Map<String, Object>{ 'type' => 'RecordType' },
          'DeveloperName' => rtDevName
        }
      );
    }
    return (Account) JSON.deserialize(JSON.serialize(m), Account.class);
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

  /** Links already inserted, unparented files to the account in ONE insert (one trigger run for all links). */
  private static void linkFiles(Id accId, String titlePrefix) {
    String pattern = titlePrefix + '%';
    List<ContentDocumentLink> links = new List<ContentDocumentLink>();
    for (ContentVersion cv : [SELECT ContentDocumentId FROM ContentVersion WHERE Title LIKE :pattern]) {
      links.add(new ContentDocumentLink(LinkedEntityId = accId, ContentDocumentId = cv.ContentDocumentId, ShareType = 'V'));
    }
    insert links;
  }

  /** To = queue email for the country, CSR rows replaced (the real CSR_Contact__mdt rows must never be used in a test). */
  private static void useQueue(String country, String queueEmail) {
    SalesRecommendationNotifier.queueEmailOverride = new Map<String, List<String>>{ country => new List<String>{ queueEmail } };
    csrRow(CSR_NAME, CSR_EMAIL, true);
  }

  private static void csrRow(String name, String email, Boolean active) {
    SalesRecommendationNotifier.csrOverride = new Map<String, CSR_Contact__mdt>{
      'fixture' => new CSR_Contact__mdt(CSR_Name__c = name, Email__c = email, Active__c = active)
    };
  }

  private static void csrNone() {
    SalesRecommendationNotifier.csrOverride = new Map<String, CSR_Contact__mdt>();
  }

  private static void insertMatrix(String process, Boolean active, String country, String queueName) {
    insert new User_Matrix__c(
      ObjectName__c = 'Account',
      Process_Name__c = process,
      IsActive__c = active,
      Country__c = country,
      Queue_Name__c = queueName,
      Approval_Level__c = 'Single level',
      Approver_Type__c = 'Queue'
    );
  }

  /** Exactly one Approved ProcessInstance for each id (the first, finished approval). */
  private static void approvedOnce(List<Id> ids) {
    Map<Id, Integer> counts = new Map<Id, Integer>();
    for (Id i : ids) {
      counts.put(i, 1);
    }
    SalesRecommendationNotifier.approvedCountOverride = counts;
  }

  /**
   * Runs notify() inline (Queueable limit filled) and returns how many sendEmail calls it made. Call inside start/stop.
   * Unless the test already set approvedCountOverride, every id counts as having exactly one Approved request.
   */
  private static Integer sendInline(List<Id> ids) {
    if (SalesRecommendationNotifier.approvedCountOverride == null) {
      approvedOnce(ids);
    }
    while (Limits.getQueueableJobs() < Limits.getLimitQueueableJobs()) {
      System.enqueueJob(new Filler());
    }
    Integer before = Limits.getEmailInvocations();
    SalesRecommendationNotifier.notify(ids);
    return Limits.getEmailInvocations() - before;
  }

  private static Integer sendInline(Id accId) {
    Integer sent;
    Test.startTest();
    sent = sendInline(new List<Id>{ accId });
    Test.stopTest();
    return sent;
  }

  private static List<Error_Log__c> logs() {
    return [
      SELECT ErrorMessage__c, RelatedToId__c, MethodName__c, ExceptionType__c
      FROM Error_Log__c
      WHERE ClassName__c = :CLASS_NAME
    ];
  }

  private static Integer logsFor(Id accId, String messagePrefix) {
    Integer n = 0;
    for (Error_Log__c l : logs()) {
      if (
        l.RelatedToId__c == String.valueOf(accId) &&
        (messagePrefix == null || (l.ErrorMessage__c != null && l.ErrorMessage__c.startsWith(messagePrefix)))
      ) {
        n++;
      }
    }
    return n;
  }

  private static Integer notifierJobs() {
    return [SELECT COUNT() FROM AsyncApexJob WHERE ApexClass.Name = :CLASS_NAME];
  }

  private static void assertNoQueue(Account acc, Integer sent, String why) {
    Assert.areEqual(0, sent, why + ': nothing sent');
    List<Error_Log__c> l = logs();
    Assert.areEqual(1, l.size(), why + ': one error log');
    Assert.areEqual(String.valueOf(acc.Id), l[0].RelatedToId__c, why + ': the log names the account');
    Assert.isTrue(l[0].ErrorMessage__c.startsWith(NO_QUEUE_MSG), why + ': message: ' + l[0].ErrorMessage__c);
    Assert.areEqual('notify', l[0].MethodName__c, why + ': method name');
    Assert.areEqual('EmailSendError', l[0].ExceptionType__c, why + ': exception type');
  }

  // ------------------------------------------------------------------ gate (isEligible)

  // AC1: US and Canada, by ISO code or by country name, Branch + Sold-To + no SAP number
  @IsTest
  static void usAndCanadaSoldToBranchAreEligibleByCodeOrName() {
    for (String country : new List<String>{ 'US', 'CA', 'USA', 'Canada', ' us ', 'canada' }) {
      Assert.isTrue(
        SalesRecommendationNotifier.isEligible(memAccount(country, 'Branch', 'BP01', null)),
        'AC1: eligible country ' + country
      );
    }
    Assert.isTrue(
      SalesRecommendationNotifier.isEligible(memAccount('US', 'Branch', 'BP01', '')),
      'AC1: a blank (not null) SAP number counts as blank'
    );
  }

  // AC4: any other country (or none) is out
  @IsTest
  static void otherOrBlankCountryIsNotEligible() {
    for (String country : new List<String>{ 'IN', 'India', 'LK', 'XX', '', null }) {
      Assert.isFalse(
        SalesRecommendationNotifier.isEligible(memAccount(country, 'Branch', 'BP01', null)),
        'AC4: country ' + country + ' is not US / Canada'
      );
    }
  }

  // AC2: a SAP customer number means this is not the first approval of a new customer
  @IsTest
  static void accountWithSapNumberIsNotEligible() {
    Assert.isFalse(
      SalesRecommendationNotifier.isEligible(memAccount('US', 'Branch', 'BP01', '7012345')),
      'AC2: AccountNumber filled'
    );
  }

  // AC4: Entity accounts and accounts without a record type are out
  @IsTest
  static void onlyBranchRecordTypeIsEligible() {
    Assert.isFalse(
      SalesRecommendationNotifier.isEligible(memAccount('US', 'Parent_Entity', 'BP01', null)),
      'AC4: Parent_Entity'
    );
    Assert.isFalse(
      SalesRecommendationNotifier.isEligible(memAccount('US', null, 'BP01', null)),
      'AC4: no record type loaded'
    );
  }

  // AC4: only the Sold-To grouping (BP01); Bill-To only (BP06), Ship-To only (BP05) and blank are out
  @IsTest
  static void onlySoldToGroupingIsEligible() {
    for (String pfg : new List<String>{ 'BP05', 'BP06', '', null }) {
      Assert.isFalse(
        SalesRecommendationNotifier.isEligible(memAccount('US', 'Branch', pfg, null)),
        'AC4: grouping ' + pfg
      );
    }
  }

  @IsTest
  static void nullAccountIsNotEligible() {
    Assert.isFalse(SalesRecommendationNotifier.isEligible(null), 'null account');
  }

  // ------------------------------------------------------------------ email (inline run, counts measurable)

  // AC1: US Sold-To Branch, first approval -> exactly one send, files attached, nothing logged
  @IsTest
  static void usSoldToBranchFirstApprovalSendsOneEmailWithTheFiles() {
    Account acc = insertUsAccount();
    insert new List<ContentVersion>{
      file('Credit Application', 'Credit Application', acc.Id),
      file('W-9', 'W-9', acc.Id)
    };
    useQueue('US', Q_EMAIL_ADDRESS);

    Integer sent = sendInline(acc.Id);

    Assert.areEqual(1, sent, 'AC1: one sendEmail call');
    Assert.areEqual(0, logs().size(), 'AC1: valid To / CC / attachments, nothing logged');
    Assert.areEqual(
      2,
      SalesRecommendationNotifier.selectAttachments(acc.Id).versionIds.size(),
      'AC1: both customer files are what gets attached'
    );
  }

  // AC1: Canada
  @IsTest
  static void canadaSoldToBranchSendsOneEmail() {
    Account acc = insertAccount('CA', 'Branch', 'BP01', null);
    useQueue('CA', Q_EMAIL_ADDRESS);

    Integer sent = sendInline(acc.Id);

    Assert.areEqual(1, sent, 'AC1: Canada is eligible');
    Assert.areEqual(0, logs().size(), 'no error logged');
  }

  // AC1: the To address is the finance queue address (an invalid queue address makes sendEmail fail for this account)
  @IsTest
  static void toAddressIsTheFinanceQueueAddress() {
    Account acc = insertUsAccount();
    useQueue('US', 'not-an-email-address');

    Integer sent = sendInline(acc.Id);

    Assert.areEqual(1, sent, 'the message was sent');
    Assert.areEqual(1, logsFor(acc.Id, null), 'AC1: the queue address is on the message (rejected), logged for the account');
  }

  // AC1: the CSR (CSR_Contact__mdt) is copied (an invalid CSR address makes sendEmail fail for this account)
  @IsTest
  static void csrAddressIsCopied() {
    Account acc = insertUsAccount();
    useQueue('US', Q_EMAIL_ADDRESS);
    csrRow(CSR_NAME, 'not-an-email-address', true);

    Integer sent = sendInline(acc.Id);

    Assert.areEqual(1, sent, 'the message was sent');
    Assert.areEqual(1, logsFor(acc.Id, null), 'AC1: the CSR address is on the message (rejected), logged for the account');
  }

  // AC1: an inactive or blank CSR row is not copied (same invalid address, but never used)
  @IsTest
  static void inactiveCsrRowIsNotCopied() {
    Account acc = insertUsAccount();
    useQueue('US', Q_EMAIL_ADDRESS);
    csrRow(CSR_NAME, 'not-an-email-address', false);

    Integer sent = sendInline(acc.Id);

    Assert.areEqual(1, sent, 'the message was sent');
    Assert.areEqual(0, logs().size(), 'an inactive CSR row is ignored, so the message is valid');
  }

  // AC1: the account's CSR name is matched case-insensitively and trimmed
  @IsTest
  static void csrNameMatchIgnoresCaseAndSpaces() {
    Account acc = insertUsAccount();
    useQueue('US', Q_EMAIL_ADDRESS);
    csrRow('  REKHA patel ', 'not-an-email-address', true);

    sendInline(acc.Id);

    Assert.areEqual(1, logsFor(acc.Id, null), 'the CSR row matched (its address was put on the message)');
  }

  // AC1: an account whose CSR has no row, or an inactive owner, still gets the email (nobody to copy is not an error)
  @IsTest
  static void inactiveOwnerAndUnmatchedCsrStillSend() {
    Account acc = newAccount('US', 'Branch', 'BP01', null, CSR_NAME);
    acc.OwnerId = userId(OWNER_OFF);
    insert acc;
    System.runAs(new User(Id = UserInfo.getUserId())) {
      update new User(Id = userId(OWNER_OFF), IsActive = false);
    }
    useQueue('US', Q_EMAIL_ADDRESS);
    csrRow('Someone Else', CSR_EMAIL, true);

    Integer sent = sendInline(acc.Id);

    Assert.areEqual(1, sent, 'still one send');
    Assert.areEqual(0, logs().size(), 'no error logged');
  }

  // AC1: the queue address as an account's own owner/CSR address is not a problem (To wins, no duplicate CC)
  @IsTest
  static void queueAddressEqualToOwnerAddressStillSends() {
    Account acc = insertUsAccount();
    useQueue('US', OWNER.toUpperCase());

    Integer sent = sendInline(acc.Id);

    Assert.areEqual(1, sent, 'one send');
    Assert.areEqual(0, logs().size(), 'owner address deduplicated against To, no failure');
  }

  // AC2: AccountNumber filled (e.g. acc-58 style re-approval of an existing customer) -> nothing sent
  @IsTest
  static void accountWithSapNumberSendsNothing() {
    Account acc = insertAccount('US', 'Branch', 'BP01', '7012345');
    useQueue('US', Q_EMAIL_ADDRESS);

    Integer sent = sendInline(acc.Id);

    Assert.areEqual(0, sent, 'AC2: no email for an account with a SAP number');
    Assert.areEqual(0, logs().size(), 'AC2: not an error either');
  }

  // AC3: a previous Approved request exists (two Approved in total) -> skipped, not an error
  @IsTest
  static void secondApprovalIsSkipped() {
    Account acc = insertUsAccount();
    useQueue('US', Q_EMAIL_ADDRESS);
    SalesRecommendationNotifier.approvedCountOverride = new Map<Id, Integer>{ acc.Id => 2 };

    Integer sent = sendInline(acc.Id);

    Assert.areEqual(0, sent, 'AC3: not the first approval');
    Assert.areEqual(0, logs().size(), 'AC3: not an error');
  }

  // AC3: exactly one Approved request (the one that just finished) -> sent
  @IsTest
  static void firstApprovalCountOfOneStillSends() {
    Account acc = insertUsAccount();
    useQueue('US', Q_EMAIL_ADDRESS);
    SalesRecommendationNotifier.approvedCountOverride = new Map<Id, Integer>{ acc.Id => 1 };

    Integer sent = sendInline(acc.Id);

    Assert.areEqual(1, sent, 'AC3: reject -> resubmit -> approve is still the first Approved request');
  }

  // AC3: no Approved request found (status set without an approval, or not committed yet) -> not sent, logged
  @IsTest
  static void noApprovedRequestIsLoggedAndNothingIsSent() {
    Account acc = insertUsAccount();
    useQueue('US', Q_EMAIL_ADDRESS);
    SalesRecommendationNotifier.approvedCountOverride = new Map<Id, Integer>{ acc.Id => 0 };

    Integer sent = sendInline(acc.Id);

    Assert.areEqual(0, sent, 'AC3: no Approved request, no email');
    Assert.areEqual(1, logsFor(acc.Id, NO_APPROVAL_MSG), 'AC3: logged against the account');
    Assert.areEqual(1, logs().size(), 'only that log');
  }

  // AC3: an account that is missing from the counts counts as 0 Approved requests
  @IsTest
  static void accountMissingFromTheApprovedCountsIsTreatedAsZero() {
    Account acc = insertUsAccount();
    useQueue('US', Q_EMAIL_ADDRESS);
    SalesRecommendationNotifier.approvedCountOverride = new Map<Id, Integer>();

    Integer sent = sendInline(acc.Id);

    Assert.areEqual(0, sent, 'AC3: unknown count is not "first approval"');
    Assert.areEqual(1, logsFor(acc.Id, NO_APPROVAL_MSG), 'AC3: logged');
  }

  // AC3: one account of a batch with one Approved request is sent, the one with two is skipped silently, the one with none logged
  @IsTest
  static void approvedCountDecidesPerAccountInABatch() {
    Account once = insertUsAccount();
    Account twice = insertUsAccount();
    Account none = insertUsAccount();
    useQueue('US', Q_EMAIL_ADDRESS);
    SalesRecommendationNotifier.approvedCountOverride = new Map<Id, Integer>{ once.Id => 1, twice.Id => 2, none.Id => 0 };

    Integer sent;
    Test.startTest();
    sent = sendInline(new List<Id>{ once.Id, twice.Id, none.Id });
    Test.stopTest();

    Assert.areEqual(1, sent, 'one sendEmail call, for the account with exactly one Approved request');
    List<Error_Log__c> l = logs();
    Assert.areEqual(1, l.size(), 'AC3: only the account with none is logged (two is skipped silently)');
    Assert.areEqual(String.valueOf(none.Id), l[0].RelatedToId__c, 'the log names the account without an Approved request');
  }

  // a failed send of an account that has files is retried ONCE without the attachments (second sendEmail call, second failure
  // logged); the render guard flags are back to their defaults afterwards
  @IsTest
  static void failedSendWithFilesIsRetriedOnceWithoutAttachments() {
    Account acc = insertUsAccount();
    insert file('Spec Sheet', 'W-9', acc.Id);
    useQueue('US', 'not-an-email-address');

    Integer sent = sendInline(acc.Id);

    Assert.areEqual(2, sent, 'first send with the files, one retry without them');
    Assert.areEqual(2, logsFor(acc.Id, null), 'both failures are logged for the account');
    Assert.isFalse(SalesRecommendationNoticeController.renderAllowed, 'the template guard is closed again');
    Assert.isTrue(SalesRecommendationNoticeController.attachmentsFailedIds.isEmpty(), 'the retry flag is cleared');
  }

  // a failed send without files has nothing to retry without
  @IsTest
  static void failedSendWithoutFilesIsNotRetried() {
    Account acc = insertUsAccount();
    useQueue('US', 'not-an-email-address');

    Integer sent = sendInline(acc.Id);

    Assert.areEqual(1, sent, 'one send, no retry');
    Assert.areEqual(1, logsFor(acc.Id, null), 'one failure logged');
  }

  // a file of a type Finance does not get is not attached, so a failed send has nothing to retry without
  @IsTest
  static void failedSendWithOnlyIgnoredFilesIsNotRetried() {
    Account acc = insertUsAccount();
    insert file('Other Doc', 'Other', acc.Id);
    useQueue('US', 'not-an-email-address');

    Integer sent = sendInline(acc.Id);

    Assert.areEqual(1, sent, 'no attachments, no retry');
    Assert.areEqual(1, logsFor(acc.Id, null), 'one failure logged');
  }

  // AC7: an empty To list for the country is the same as no queue: logged, nothing sent
  @IsTest
  static void emptyQueueAddressListIsLoggedAndNothingIsSent() {
    Account acc = insertUsAccount();
    csrNone();
    SalesRecommendationNotifier.queueEmailOverride = new Map<String, List<String>>{ 'US' => new List<String>() };

    Integer sent = sendInline(acc.Id);

    assertNoQueue(acc, sent, 'AC7 empty address list');
  }

  // AC4: India Branch Sold-To
  @IsTest
  static void indiaAccountSendsNothing() {
    Account acc = insertAccount('IN', 'Branch', 'BP01', null);
    useQueue('US', Q_EMAIL_ADDRESS);

    Integer sent = sendInline(acc.Id);

    Assert.areEqual(0, sent, 'AC4: India is out');
    Assert.areEqual(0, logs().size(), 'AC4: not an error');
  }

  // AC4: Entity record type
  @IsTest
  static void parentEntityAccountSendsNothing() {
    Account acc = insertAccount('US', 'Parent_Entity', 'BP01', null);
    useQueue('US', Q_EMAIL_ADDRESS);

    Integer sent = sendInline(acc.Id);

    Assert.areEqual(0, sent, 'AC4: Parent_Entity is out');
    Assert.areEqual(0, logs().size(), 'AC4: not an error');
  }

  // AC4: Ship-To only
  @IsTest
  static void shipToOnlyAccountSendsNothing() {
    Account acc = insertAccount('US', 'Branch', 'BP05', null);
    useQueue('US', Q_EMAIL_ADDRESS);

    Integer sent = sendInline(acc.Id);

    Assert.areEqual(0, sent, 'AC4: BP05 is out');
    Assert.areEqual(0, logs().size(), 'AC4: not an error');
  }

  // AC4: Bill-To only
  @IsTest
  static void billToOnlyAccountSendsNothing() {
    Account acc = insertAccount('US', 'Branch', 'BP06', null);
    useQueue('US', Q_EMAIL_ADDRESS);

    Integer sent = sendInline(acc.Id);

    Assert.areEqual(0, sent, 'AC4: BP06 is out');
    Assert.areEqual(0, logs().size(), 'AC4: not an error');
  }

  // one account without a finance queue does not stop the other: US sends, CA (no CA queue) is logged
  @IsTest
  static void mixedBatchSendsTheEligibleAndLogsTheOneWithoutAQueue() {
    Account us = insertUsAccount();
    Account ca = insertAccount('CA', 'Branch', 'BP01', null);
    Account india = insertAccount('IN', 'Branch', 'BP01', null);
    useQueue('US', Q_EMAIL_ADDRESS);

    Integer sent;
    Test.startTest();
    sent = sendInline(new List<Id>{ us.Id, ca.Id, india.Id });
    Test.stopTest();

    Assert.areEqual(1, sent, 'one sendEmail call for the account that can be sent');
    List<Error_Log__c> l = logs();
    Assert.areEqual(1, l.size(), 'only the account without a queue is logged');
    Assert.areEqual(String.valueOf(ca.Id), l[0].RelatedToId__c, 'the log names the Canada account');
  }

  private static Messaging.SingleEmailMessage render(Id accId) {
    Id tplId = [SELECT Id FROM EmailTemplate WHERE DeveloperName = 'Sales_Recommendation_Finance' LIMIT 1].Id;
    return Messaging.renderStoredEmailTemplate(tplId, UserInfo.getUserId(), accId);
  }

  // the body template: renders for the account, with the files list (the render guard is opened the way the notifier does)
  @IsTest
  static void storedTemplateRendersTheRecommendation() {
    Account acc = insertUsAccount();
    update new Account(Id = acc.Id, Annual_Sales_Value__c = 2500000);
    insert file('Spec Sheet', 'Credit Application', acc.Id);
    SalesRecommendationNoticeController.renderAllowed = true;

    Messaging.SingleEmailMessage m = render(acc.Id);

    Assert.isTrue(m.getSubject().contains('Sales Recommendation'), 'subject: ' + m.getSubject());
    Assert.isTrue(m.getSubject().contains(acc.Name), 'subject names the account: ' + m.getSubject());
    Assert.isTrue(m.getHtmlBody().contains('USD 2,500,000'), 'AC1: sales value in the body');
    Assert.isTrue(m.getHtmlBody().contains('Estimated Annual Sales Value'), 'recommendation section');
    Assert.isTrue(m.getHtmlBody().contains('Comments'), 'comments section');
    Assert.isTrue(m.getHtmlBody().contains('Spec Sheet.pdf'), 'AC1: attached file named in the body');
    Assert.isFalse(m.getHtmlBody().contains('could not be attached'), 'no retry note on a normal send');
    Assert.isTrue(m.getPlainTextBody().contains(acc.Name), 'plain text names the account');
  }

  // outside the notifier's sendEmail the template shows no account data (preview / another user)
  @IsTest
  static void storedTemplateShowsNoDataWhenRenderIsNotAllowed() {
    Account acc = insertUsAccount();
    update new Account(Id = acc.Id, Annual_Sales_Value__c = 2500000);
    insert file('Spec Sheet', 'Credit Application', acc.Id);

    Messaging.SingleEmailMessage m = render(acc.Id);

    Assert.isFalse(m.getHtmlBody().contains('USD 2,500,000'), 'no sales value without the guard');
    Assert.isFalse(m.getHtmlBody().contains('Spec Sheet.pdf'), 'no file names without the guard');
  }

  // retry without attachments: the body says so and lists the files to open in Salesforce
  @IsTest
  static void storedTemplateOnTheRetryTellsFinanceTheFilesCouldNotBeAttached() {
    Account acc = insertUsAccount();
    insert file('Spec Sheet', 'Credit Application', acc.Id);
    SalesRecommendationNoticeController.renderAllowed = true;
    SalesRecommendationNoticeController.attachmentsFailedIds = new Set<Id>{ acc.Id };

    Messaging.SingleEmailMessage m = render(acc.Id);

    Assert.isTrue(m.getHtmlBody().contains('could not be attached'), 'retry note in the body');
    Assert.isTrue(m.getHtmlBody().contains('Spec Sheet.pdf'), 'the file is still named, as one to open in Salesforce');
  }

  // ------------------------------------------------------------------ AC7: missing setup

  // AC7: no User Matrix row -> Error_Log__c for the account, nothing sent, no exception
  @IsTest
  static void noMatrixRowIsLoggedNotThrown() {
    Account acc = insertUsAccount();
    csrNone();

    Integer sent = sendInline(acc.Id);

    assertNoQueue(acc, sent, 'AC7 no matrix row');
  }

  // AC7: a matrix row with a queue that has an email address -> sent
  @IsTest
  static void matrixQueueWithEmailSends() {
    Account acc = insertUsAccount();
    csrNone();
    insertMatrix(MATRIX_PROCESS, true, 'US', Q_EMAIL);

    Integer sent = sendInline(acc.Id);

    Assert.areEqual(1, sent, 'AC7: queue address found through the matrix');
    Assert.areEqual(0, logs().size(), 'no error logged');
  }

  // AC7: the matrix names the queue by its label as well as by its developer name
  @IsTest
  static void matrixQueueCanBeNamedByLabel() {
    Account acc = insertUsAccount();
    csrNone();
    insertMatrix(MATRIX_PROCESS, true, 'US', ' SRN Email Queue ');

    Integer sent = sendInline(acc.Id);

    Assert.areEqual(1, sent, 'AC7: queue found by Name (trimmed)');
    Assert.areEqual(0, logs().size(), 'no error logged');
  }

  // AC7: queue without an email -> its active user members are the recipients (the inactive one is skipped)
  @IsTest
  static void queueWithoutEmailFallsBackToActiveMembers() {
    Account acc = insertUsAccount();
    csrNone();
    insertMatrix(MATRIX_PROCESS, true, 'US', Q_MEMBERS);

    Integer sent = sendInline(acc.Id);

    Assert.areEqual(1, sent, 'AC7: active member emailed');
    Assert.areEqual(0, logs().size(), 'no error logged');
  }

  // AC7: queue without an email and no members -> logged
  @IsTest
  static void queueWithoutEmailAndMembersIsLogged() {
    Account acc = insertUsAccount();
    csrNone();
    insertMatrix(MATRIX_PROCESS, true, 'US', Q_EMPTY);

    Integer sent = sendInline(acc.Id);

    assertNoQueue(acc, sent, 'AC7 empty queue');
  }

  // AC7: only inactive members -> logged
  @IsTest
  static void queueWithOnlyInactiveMembersIsLogged() {
    Account acc = insertUsAccount();
    csrNone();
    insertMatrix(MATRIX_PROCESS, true, 'US', Q_INACTIVE_ONLY);

    Integer sent = sendInline(acc.Id);

    assertNoQueue(acc, sent, 'AC7 inactive members only');
  }

  // AC7: the matrix names a queue that does not exist
  @IsTest
  static void unknownQueueNameIsLogged() {
    Account acc = insertUsAccount();
    csrNone();
    insertMatrix(MATRIX_PROCESS, true, 'US', 'No_Such_Queue');

    Integer sent = sendInline(acc.Id);

    assertNoQueue(acc, sent, 'AC7 unknown queue');
  }

  // AC7: a row without a queue name
  @IsTest
  static void matrixRowWithoutQueueNameIsLogged() {
    Account acc = insertUsAccount();
    csrNone();
    insertMatrix(MATRIX_PROCESS, true, 'US', null);

    Integer sent = sendInline(acc.Id);

    assertNoQueue(acc, sent, 'AC7 blank queue name');
  }

  // AC7: an inactive matrix row is not used
  @IsTest
  static void inactiveMatrixRowIsIgnored() {
    Account acc = insertUsAccount();
    csrNone();
    insertMatrix(MATRIX_PROCESS, false, 'US', Q_EMAIL);

    Integer sent = sendInline(acc.Id);

    assertNoQueue(acc, sent, 'AC7 inactive row');
  }

  // AC7: a row of another country is not used
  @IsTest
  static void matrixRowOfAnotherCountryIsIgnored() {
    Account acc = insertUsAccount();
    csrNone();
    insertMatrix(MATRIX_PROCESS, true, 'CA', Q_EMAIL);

    Integer sent = sendInline(acc.Id);

    assertNoQueue(acc, sent, 'AC7 other country');
  }

  // AC7: a row of another process is not used
  @IsTest
  static void matrixRowOfAnotherProcessIsIgnored() {
    Account acc = insertUsAccount();
    csrNone();
    insertMatrix('Some Other Process', true, 'US', Q_EMAIL);

    Integer sent = sendInline(acc.Id);

    assertNoQueue(acc, sent, 'AC7 other process');
  }

  // AC7: the email invocation limit is reached -> not sent, no exception, logged
  @IsTest
  static void emailInvocationLimitIsLoggedNotThrown() {
    Account acc = insertUsAccount();
    useQueue('US', Q_EMAIL_ADDRESS);

    Integer sent;
    Test.startTest();
    for (Integer i = 0; i < Limits.getLimitEmailInvocations(); i++) {
      Messaging.SingleEmailMessage m = new Messaging.SingleEmailMessage();
      m.setToAddresses(new List<String>{ 'filler@acc22srn.invalid' });
      m.setSubject('filler');
      m.setPlainTextBody('filler');
      Messaging.sendEmail(new List<Messaging.SingleEmailMessage>{ m }, false);
    }
    sent = sendInline(new List<Id>{ acc.Id });
    Test.stopTest();

    Assert.areEqual(0, sent, 'no sendEmail call once the limit is reached');
    Integer limitLogs = 0;
    for (Error_Log__c l : logs()) {
      if (l.ErrorMessage__c != null && l.ErrorMessage__c.contains('limit reached')) {
        limitLogs++;
      }
    }
    Assert.areEqual(1, limitLogs, 'the limit guard is logged');
  }

  // ------------------------------------------------------------------ input / users / bulk

  @IsTest
  static void nullEmptyAndNullElementInputIsANoOp() {
    csrNone();
    Test.startTest();
    SalesRecommendationNotifier.notify(null);
    SalesRecommendationNotifier.notify(new List<Id>());
    SalesRecommendationNotifier.notify(new List<Id>{ null });
    Test.stopTest();

    Assert.areEqual(0, notifierJobs(), 'bad input queues nothing');
    Assert.areEqual(0, logs().size(), 'bad input is not an error');
  }

  @IsTest
  static void idOfAnotherObjectNeverThrowsAndSendsNothing() {
    useQueue('US', Q_EMAIL_ADDRESS);

    Integer sent;
    Test.startTest();
    sent = sendInline(new List<Id>{ UserInfo.getUserId() });
    Test.stopTest();

    Assert.areEqual(0, sent, 'an Id that is not an Account matches nothing');
    Assert.areEqual(0, logs().size(), 'not an error');
  }

  // runs as the last approver: a sales user and a user with no Account access (queries are system mode)
  @IsTest
  static void usersWithoutAccountAccessStillSend() {
    Account acc = insertUsAccount();
    insert file('Spec Sheet', 'W-9', acc.Id);
    useQueue('US', Q_EMAIL_ADDRESS);

    Integer salesSent;
    Integer noAccessSent;
    Test.startTest();
    System.runAs(new User(Id = userId(SALES))) {
      salesSent = sendInline(new List<Id>{ acc.Id });
    }
    System.runAs(new User(Id = userId(NO_ACCESS))) {
      noAccessSent = sendInline(new List<Id>{ acc.Id });
    }
    Test.stopTest();

    Assert.areEqual(1, salesSent, 'a sales user finishing the approval still sends');
    Assert.areEqual(1, noAccessSent, 'a user without Account access still sends');
    Assert.areEqual(0, logs().size(), 'no error logged');
  }

  // 251 eligible accounts, inline: one sendEmail call, queries do not grow with the number of accounts
  @IsTest
  static void bulkOf251AccountsSendsInOneCallWithBoundedQueries() {
    List<Account> accs = new List<Account>();
    for (Integer i = 0; i < 251; i++) {
      accs.add(newAccount('US', 'Branch', 'BP01', null, CSR_NAME));
    }
    insert accs;
    List<Id> ids = new List<Id>(new Map<Id, Account>(accs).keySet());
    useQueue('US', Q_EMAIL_ADDRESS);

    Integer sent;
    Integer queries;
    Test.startTest();
    Integer before = Limits.getQueries();
    sent = sendInline(ids);
    queries = Limits.getQueries() - before;
    Test.stopTest();

    Assert.areEqual(1, sent, 'all 251 messages go out in one sendEmail call');
    Assert.areEqual(0, logs().size(), 'no limit or send error logged');
    Assert.isTrue(queries <= 15, 'SOQL does not grow with the record count: ' + queries);
  }

  // 251 eligible accounts through the real Queueable: one job, it completes and logs nothing
  @IsTest
  static void bulkOf251AccountsQueuesOneJobThatCompletes() {
    List<Account> accs = new List<Account>();
    for (Integer i = 0; i < 251; i++) {
      accs.add(newAccount('US', 'Branch', 'BP01', null, CSR_NAME));
    }
    insert accs;
    List<Id> ids = new List<Id>(new Map<Id, Account>(accs).keySet());
    useQueue('US', Q_EMAIL_ADDRESS);
    approvedOnce(ids);

    Test.startTest();
    SalesRecommendationNotifier.notify(ids);
    Test.stopTest();

    List<AsyncApexJob> jobs = [SELECT Status FROM AsyncApexJob WHERE ApexClass.Name = :CLASS_NAME];
    Assert.areEqual(1, jobs.size(), 'one job for the whole call, not one per account');
    Assert.areEqual('Completed', jobs[0].Status, 'the job finished');
    Assert.areEqual(0, logs().size(), 'nothing failed inside the job');
  }

  // ------------------------------------------------------------------ AC6: attachments (selectAttachments)

  // AC6: newest file first
  @IsTest
  static void filesAreSelectedNewestFirst() {
    Account acc = insertUsAccount();
    insert file('First File', 'W-9', acc.Id);
    insert file('Second File', 'ST-3', acc.Id);

    SalesRecommendationNotifier.Selection s = SalesRecommendationNotifier.selectAttachments(acc.Id);

    Assert.areEqual(new List<String>{ 'Second File.pdf', 'First File.pdf' }, s.attachedNames, 'AC6: newest first');
    Assert.areEqual(2, s.versionIds.size(), 'a version id per attached name');
    Assert.isTrue(s.skippedNames.isEmpty(), 'nothing skipped');
  }

  // AC6: only W-9, ST-3 and Credit Application are attached; other types, untyped files and other accounts' files are not
  // attached and not listed either
  @IsTest
  static void onlyTheFinanceDocumentTypesAreAttached() {
    Account acc = insertUsAccount();
    Account other = insertAccount('IN', 'Branch', 'BP01', null);
    insert new List<ContentVersion>{
      file('Credit Doc', 'Credit Application', acc.Id),
      file('Tax Doc', 'ST-3', acc.Id),
      file('Form', 'W-9', acc.Id),
      file('Untyped', null, acc.Id),
      file('AQL Report', 'Customer AQL', acc.Id),
      file('Other Doc', 'Other', acc.Id),
      file('Purchase Order', 'Purchase Order', acc.Id),
      file('Other Account File', 'W-9', other.Id)
    };

    SalesRecommendationNotifier.Selection s = SalesRecommendationNotifier.selectAttachments(acc.Id);

    Set<String> names = new Set<String>(s.attachedNames);
    Assert.areEqual(new Set<String>{ 'Credit Doc.pdf', 'Tax Doc.pdf', 'Form.pdf' }, names, 'AC6: attached: ' + names);
    Assert.areEqual(3, s.versionIds.size(), 'a version id per attached file');
    Assert.isTrue(s.skippedNames.isEmpty(), 'AC6: ignored types are not "skipped" either');
  }

  // AC6: only the latest version of a document counts
  @IsTest
  static void onlyTheLatestVersionOfADocumentIsAttached() {
    Account acc = insertUsAccount();
    ContentVersion v1 = file('Contract', 'Credit Application', acc.Id);
    insert v1;
    Id docId = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :v1.Id].ContentDocumentId;
    insert new ContentVersion(
      Title = 'Contract v2',
      PathOnClient = 'Contract v2.pdf',
      VersionData = Blob.valueOf('y'),
      ContentDocumentId = docId,
      ContentVersion__c = 'Credit Application'
    );

    SalesRecommendationNotifier.Selection s = SalesRecommendationNotifier.selectAttachments(acc.Id);

    Assert.areEqual(new List<String>{ 'Contract v2.pdf' }, s.attachedNames, 'AC6: the newest version only');
  }

  // AC6: more files than the default MAX_FILES (20) -> 20 attached, the rest listed as skipped, none lost
  @IsTest
  static void filesOverTheDefaultCountLimitAreSkippedAndListed() {
    Account acc = insertUsAccount();
    Integer total = SalesRecommendationNotifier.MAX_FILES + 2;
    List<ContentVersion> cvs = new List<ContentVersion>();
    for (Integer i = 0; i < total; i++) {
      cvs.add(file('Cap ' + (i < 10 ? '0' : '') + i, 'W-9', null));
    }
    insert cvs;
    linkFiles(acc.Id, 'Cap ');

    SalesRecommendationNotifier.Selection s = SalesRecommendationNotifier.selectAttachments(acc.Id);

    Assert.areEqual(20, s.attachedNames.size(), 'AC6: attached up to the limit');
    Assert.areEqual(20, s.versionIds.size(), 'version id per attached file');
    Assert.areEqual(2, s.skippedNames.size(), 'AC6: the rest is listed as skipped');
    Set<String> all = new Set<String>(s.attachedNames);
    all.addAll(s.skippedNames);
    Assert.areEqual(total, all.size(), 'every file is either attached or skipped');
  }

  // AC6: a small MAX_FILES -> the newest files are attached, the older ones skipped and listed
  @IsTest
  static void filesOverASmallCountLimitKeepTheNewestAndListTheRest() {
    Account acc = insertUsAccount();
    insert file('Old', 'W-9', acc.Id);
    insert file('Middle', 'W-9', acc.Id);
    insert file('New', 'W-9', acc.Id);
    SalesRecommendationNotifier.MAX_FILES = 2;

    SalesRecommendationNotifier.Selection s = SalesRecommendationNotifier.selectAttachments(acc.Id);

    Assert.areEqual(new List<String>{ 'New.pdf', 'Middle.pdf' }, s.attachedNames, 'AC6: the two newest are attached');
    Assert.areEqual(new List<String>{ 'Old.pdf' }, s.skippedNames, 'AC6: the oldest is skipped and listed');
    Assert.areEqual(2, s.versionIds.size(), 'version id per attached file');
  }

  // AC6: byte budget: a file that does not fit is skipped and listed, a smaller older file is still attached
  @IsTest
  static void fileOverTheByteBudgetIsSkippedButASmallerOlderOneIsStillAttached() {
    Account acc = insertUsAccount();
    insert fileOfSize('Tiny', 'W-9', acc.Id, 2);
    insert fileOfSize('Mid', 'ST-3', acc.Id, 6);
    insert fileOfSize('Big', 'Credit Application', acc.Id, 10);
    SalesRecommendationNotifier.MAX_BYTES = 8;

    SalesRecommendationNotifier.Selection s = SalesRecommendationNotifier.selectAttachments(acc.Id);

    Assert.areEqual(new List<String>{ 'Mid.pdf', 'Tiny.pdf' }, s.attachedNames, 'AC6: Mid (6) + Tiny (2) = 8 bytes fit');
    Assert.areEqual(new List<String>{ 'Big.pdf' }, s.skippedNames, 'AC6: the newest, 10 byte file does not fit and is listed');
    Assert.areEqual(2, s.versionIds.size(), 'version id per attached file');
  }

  // AC6: the budget is cumulative: once it is used up later (older) files are skipped too
  @IsTest
  static void filesThatTogetherExceedTheByteBudgetAreSkippedInOrder() {
    Account acc = insertUsAccount();
    insert fileOfSize('First', 'W-9', acc.Id, 5);
    insert fileOfSize('Second', 'W-9', acc.Id, 5);
    SalesRecommendationNotifier.MAX_BYTES = 8;

    SalesRecommendationNotifier.Selection s = SalesRecommendationNotifier.selectAttachments(acc.Id);

    Assert.areEqual(new List<String>{ 'Second.pdf' }, s.attachedNames, 'AC6: newest first fits');
    Assert.areEqual(new List<String>{ 'First.pdf' }, s.skippedNames, 'AC6: 5 + 5 > 8, so the older one is skipped');
  }

  // the skipped list is what the email body shows; a small limit makes the inline run still send once without errors
  @IsTest
  static void sendWithSkippedFilesStillSendsOnce() {
    Account acc = insertUsAccount();
    insert fileOfSize('Small', 'W-9', acc.Id, 2);
    insert fileOfSize('Large', 'W-9', acc.Id, 10);
    SalesRecommendationNotifier.MAX_BYTES = 8;
    useQueue('US', Q_EMAIL_ADDRESS);

    Integer sent = sendInline(acc.Id);

    Assert.areEqual(1, sent, 'one send');
    Assert.areEqual(0, logs().size(), 'no error logged');
  }

  // AC6: an account with no files, an unknown account and a null id never throw
  @IsTest
  static void accountWithoutFilesAndBadIdsGiveAnEmptySelection() {
    Account acc = insertUsAccount();

    for (Id target : new List<Id>{ acc.Id, null, Id.valueOf('001000000000001AAA'), UserInfo.getUserId() }) {
      SalesRecommendationNotifier.Selection s = SalesRecommendationNotifier.selectAttachments(target);
      Assert.isNotNull(s, 'a selection for ' + target);
      Assert.isTrue(s.versionIds.isEmpty() && s.attachedNames.isEmpty() && s.skippedNames.isEmpty(), 'empty for ' + target);
    }
  }

  // ------------------------------------------------------------------ manual send (UFRS Account-29, sendManual)
  // sendManual is synchronous, so the email count is read around the call itself (Limits.getEmailInvocations delta).

  private static Integer manualSent;

  private static SalesRecommendationNotifier.ManualResult manual(Id accId) {
    SalesRecommendationNotifier.ManualResult r;
    Test.startTest();
    Integer before = Limits.getEmailInvocations();
    r = SalesRecommendationNotifier.sendManual(accId);
    manualSent = Limits.getEmailInvocations() - before;
    Test.stopTest();
    return r;
  }

  private static void approvedCount(Id accId, Integer n) {
    SalesRecommendationNotifier.approvedCountOverride = new Map<Id, Integer>{ accId => n };
  }

  // AC29-1: US Sold-To Branch with one approval -> sent once, "1 file attached", nothing logged
  @IsTest
  static void manualSendSucceedsWithOneAttachedFile() {
    Account acc = insertUsAccount();
    insert file('Manual W9', 'W-9', acc.Id);
    useQueue('US', Q_EMAIL_ADDRESS);
    approvedCount(acc.Id, 1);

    SalesRecommendationNotifier.ManualResult r = manual(acc.Id);

    Assert.isTrue(r.success, 'AC29-1: ' + r.message);
    Assert.areEqual('Sent to Finance (1 file attached).', r.message, 'AC29-1: message');
    Assert.areEqual(1, manualSent, 'AC29-1: one sendEmail call');
    Assert.areEqual(0, logs().size(), 'AC29-1: valid To / CC, nothing logged');
  }

  // AC29-1: Canada
  @IsTest
  static void manualSendWorksForCanada() {
    Account acc = insertAccount('CA', 'Branch', 'BP01', null);
    useQueue('CA', Q_EMAIL_ADDRESS);
    approvedCount(acc.Id, 1);

    SalesRecommendationNotifier.ManualResult r = manual(acc.Id);

    Assert.isTrue(r.success, 'Canada: ' + r.message);
    Assert.areEqual(1, manualSent, 'Canada: one send');
  }

  // AC29-2: resend: an account that already has a SAP number and two approvals can be sent again
  @IsTest
  static void manualResendIsAllowedWithSapNumberAndTwoApprovals() {
    Account acc = insertAccount('US', 'Branch', 'BP01', '7012345');
    useQueue('US', Q_EMAIL_ADDRESS);
    approvedCount(acc.Id, 2);

    SalesRecommendationNotifier.ManualResult r = manual(acc.Id);

    Assert.isTrue(r.success, 'AC29-2: ' + r.message);
    Assert.areEqual(1, manualSent, 'AC29-2: sent');
  }

  // no matching files: still sent, the message says so
  @IsTest
  static void manualSendWithoutFilesSaysNoMatchingFiles() {
    Account acc = insertUsAccount();
    insert file('Not Finance', 'Other', acc.Id);
    useQueue('US', Q_EMAIL_ADDRESS);
    approvedCount(acc.Id, 1);

    SalesRecommendationNotifier.ManualResult r = manual(acc.Id);

    Assert.isTrue(r.success, r.message);
    Assert.areEqual('Sent to Finance (no matching customer files found to attach).', r.message, 'no files message');
    Assert.areEqual(1, manualSent, 'sent');
  }

  // AC29-3: Resale Certificate, Sales & Use Tax and Legal Document are attached; other and untyped files are not
  @IsTest
  static void manualSendAttachesTheNewDocumentTypesOnly() {
    Account acc = insertUsAccount();
    insert new List<ContentVersion>{
      file('Resale Doc', 'Resale Certificate', acc.Id),
      file('Tax Doc', 'Sales & Use Tax', acc.Id),
      file('Legal Doc', 'Legal Document', acc.Id),
      file('Other Doc', 'Other', acc.Id),
      file('Untyped Doc', null, acc.Id)
    };
    useQueue('US', Q_EMAIL_ADDRESS);
    approvedCount(acc.Id, 1);

    SalesRecommendationNotifier.ManualResult r = manual(acc.Id);

    Assert.areEqual('Sent to Finance (3 files attached).', r.message, 'AC29-3: three new types attached');
    Set<String> names = new Set<String>(SalesRecommendationNotifier.selectAttachments(acc.Id).attachedNames);
    Assert.areEqual(new Set<String>{ 'Resale Doc.pdf', 'Tax Doc.pdf', 'Legal Doc.pdf' }, names, 'AC29-3: attached: ' + names);
  }

  // file count cap: the message mentions the files left out
  @IsTest
  static void manualSendMentionsSkippedFiles() {
    Account acc = insertUsAccount();
    insert file('Cap One', 'W-9', acc.Id);
    insert file('Cap Two', 'W-9', acc.Id);
    SalesRecommendationNotifier.MAX_FILES = 1;
    useQueue('US', Q_EMAIL_ADDRESS);
    approvedCount(acc.Id, 1);

    SalesRecommendationNotifier.ManualResult r = manual(acc.Id);

    Assert.isTrue(r.success, r.message);
    Assert.areEqual(
      'Sent to Finance (1 file attached). 1 file was not attached because of the email size or file count limit.',
      r.message,
      'skipped note'
    );
  }

  // CSR is copied: an invalid CSR address makes the send fail for this account (proves it is on the message)
  @IsTest
  static void manualSendPutsTheCsrInCc() {
    Account acc = insertUsAccount();
    useQueue('US', Q_EMAIL_ADDRESS);
    csrRow(CSR_NAME, 'not-an-email-address', true);
    approvedCount(acc.Id, 1);

    SalesRecommendationNotifier.ManualResult r = manual(acc.Id);

    Assert.isFalse(r.success, 'the rejected CC address fails the send');
    Assert.areEqual(1, manualSent, 'one send attempt (no files, so no retry)');
    Assert.areEqual(1, logsFor(acc.Id, null), 'the CSR address was on the message: failure logged for the account');
  }

  // a failed send with files is retried once without them (two sendEmail calls); both fail here, so the user is told
  @IsTest
  static void manualSendFailureWithFilesRetriesOnceAndReportsFailure() {
    Account acc = insertUsAccount();
    insert file('Retry W9', 'W-9', acc.Id);
    useQueue('US', 'not-an-email-address');
    approvedCount(acc.Id, 1);

    SalesRecommendationNotifier.ManualResult r = manual(acc.Id);

    Assert.isFalse(r.success, 'both attempts failed');
    Assert.isTrue(r.message.startsWith('The email could not be sent to Finance'), r.message);
    Assert.areEqual(2, manualSent, 'with files, then once without');
    Assert.areEqual(2, logsFor(acc.Id, null), 'both failures logged');
    Assert.isFalse(SalesRecommendationNoticeController.renderAllowed, 'the template guard is closed again');
  }

  // gate: not a US/Canada Sold-To Branch account -> refused, nothing sent, not an error
  @IsTest
  static void manualSendRefusesAccountsOutsideTheTarget() {
    Account entity = insertAccount('US', 'Parent_Entity', 'BP01', null);
    Account shipTo = insertAccount('US', 'Branch', 'BP05', null);
    Account india = insertAccount('IN', 'Branch', 'BP01', null);
    useQueue('US', Q_EMAIL_ADDRESS);
    SalesRecommendationNotifier.approvedCountOverride = new Map<Id, Integer>{ entity.Id => 1, shipTo.Id => 1, india.Id => 1 };

    Test.startTest();
    Integer before = Limits.getEmailInvocations();
    List<SalesRecommendationNotifier.ManualResult> rs = new List<SalesRecommendationNotifier.ManualResult>{
      SalesRecommendationNotifier.sendManual(entity.Id),
      SalesRecommendationNotifier.sendManual(shipTo.Id),
      SalesRecommendationNotifier.sendManual(india.Id)
    };
    Integer sent = Limits.getEmailInvocations() - before;
    Test.stopTest();

    for (SalesRecommendationNotifier.ManualResult r : rs) {
      Assert.isFalse(r.success, 'refused');
      Assert.isTrue(r.message.startsWith('This is not a USA or Canada Sold-To branch account'), r.message);
    }
    Assert.areEqual(0, sent, 'nothing sent');
    Assert.areEqual(0, logs().size(), 'not an error');
  }

  // gate: no Approved approval -> refused
  @IsTest
  static void manualSendRefusesAnAccountThatIsNotApprovedYet() {
    Account acc = insertUsAccount();
    useQueue('US', Q_EMAIL_ADDRESS);
    approvedCount(acc.Id, 0);

    SalesRecommendationNotifier.ManualResult r = manual(acc.Id);

    Assert.isFalse(r.success, 'not approved');
    Assert.isTrue(r.message.contains('has not been approved yet'), r.message);
    Assert.areEqual(0, manualSent, 'nothing sent');
  }

  // gate: an account missing from the counts counts as not approved
  @IsTest
  static void manualSendTreatsAMissingApprovalCountAsNotApproved() {
    Account acc = insertUsAccount();
    useQueue('US', Q_EMAIL_ADDRESS);
    SalesRecommendationNotifier.approvedCountOverride = new Map<Id, Integer>();

    SalesRecommendationNotifier.ManualResult r = manual(acc.Id);

    Assert.isFalse(r.success, 'not approved');
    Assert.areEqual(0, manualSent, 'nothing sent');
  }

  // gate: running user without edit access -> refused (the approval count is satisfied, so only access can refuse)
  @IsTest
  static void manualSendRefusesAUserWithoutEditAccess() {
    Account acc = insertUsAccount();
    useQueue('US', Q_EMAIL_ADDRESS);
    approvedCount(acc.Id, 1);

    SalesRecommendationNotifier.ManualResult r;
    System.runAs(new User(Id = userId(NO_ACCESS))) {
      r = manual(acc.Id);
    }

    Assert.isFalse(r.success, 'no edit access');
    Assert.areEqual('You do not have edit access to this account.', r.message, 'generic denial');
    Assert.areEqual(0, manualSent, 'nothing sent');
  }

  // access is checked first: a user without edit access gets the same denial for a wrong-type, unapproved account (no leak)
  @IsTest
  static void manualSendDeniesNoAccessUserTheSameWayForAnyAccount() {
    Account india = insertAccount('IN', 'Branch', 'BP01', null);
    Account notApproved = insertUsAccount();
    useQueue('US', Q_EMAIL_ADDRESS);
    SalesRecommendationNotifier.approvedCountOverride = new Map<Id, Integer>{ india.Id => 0, notApproved.Id => 0 };

    SalesRecommendationNotifier.ManualResult wrongType;
    SalesRecommendationNotifier.ManualResult unapproved;
    System.runAs(new User(Id = userId(NO_ACCESS))) {
      Test.startTest();
      wrongType = SalesRecommendationNotifier.sendManual(india.Id);
      unapproved = SalesRecommendationNotifier.sendManual(notApproved.Id);
      Test.stopTest();
    }

    Assert.areEqual('You do not have edit access to this account.', wrongType.message, 'wrong type: no type leak');
    Assert.areEqual('You do not have edit access to this account.', unapproved.message, 'unapproved: no approval leak');
  }

  // no Finance recipient -> message to the user plus an Error_Log__c for the account
  @IsTest
  static void manualSendWithoutAFinanceRecipientLogsAndRefuses() {
    Account acc = insertUsAccount();
    csrNone();
    SalesRecommendationNotifier.queueEmailOverride = new Map<String, List<String>>();
    approvedCount(acc.Id, 1);

    SalesRecommendationNotifier.ManualResult r = manual(acc.Id);

    Assert.isFalse(r.success, 'no recipient');
    Assert.isTrue(r.message.startsWith('No Finance recipient is configured for US'), r.message);
    Assert.areEqual(0, manualSent, 'nothing sent');
    Assert.areEqual(1, logsFor(acc.Id, NO_QUEUE_MSG), 'logged for the account');
  }

  // bad input: null, unknown account, an Id of another object
  @IsTest
  static void manualSendWithNullOrUnknownIdFails() {
    useQueue('US', Q_EMAIL_ADDRESS);

    Test.startTest();
    Integer before = Limits.getEmailInvocations();
    SalesRecommendationNotifier.ManualResult nullId = SalesRecommendationNotifier.sendManual(null);
    SalesRecommendationNotifier.ManualResult unknown = SalesRecommendationNotifier.sendManual(Id.valueOf('001000000000001AAA'));
    SalesRecommendationNotifier.ManualResult otherObject = SalesRecommendationNotifier.sendManual(UserInfo.getUserId());
    manualSent = Limits.getEmailInvocations() - before;
    Test.stopTest();

    Assert.isFalse(nullId.success, 'null id');
    Assert.areEqual('No account was provided.', nullId.message, 'null id message');
    Assert.isFalse(unknown.success, 'unknown account');
    Assert.areEqual('You do not have edit access to this account.', unknown.message, 'unknown account: generic denial');
    Assert.isFalse(otherObject.success, 'Id of another object');
    Assert.areEqual('You do not have edit access to this account.', otherObject.message, 'other object: generic denial');
    Assert.areEqual(0, manualSent, 'nothing sent');
  }

  // manualGateMessage: null when the gate passes, and it never sends anything
  @IsTest
  static void manualGateMessageIsNullForAnEligibleAccountAndSendsNothing() {
    Account acc = insertUsAccount();
    useQueue('US', Q_EMAIL_ADDRESS);
    approvedCount(acc.Id, 1);

    Test.startTest();
    Integer before = Limits.getEmailInvocations();
    String msg = SalesRecommendationNotifier.manualGateMessage(acc.Id);
    Integer sent = Limits.getEmailInvocations() - before;
    Test.stopTest();

    Assert.isNull(msg, 'gate passes');
    Assert.areEqual(0, sent, 'no email');
  }

  // manualGateMessage returns the refusal text sendManual would give; the no-recipient case writes no Error_Log__c
  @IsTest
  static void manualGateMessageReturnsTheRefusalTextWithoutLogging() {
    Account india = insertAccount('IN', 'Branch', 'BP01', null);
    Account notApproved = insertUsAccount();
    useQueue('US', Q_EMAIL_ADDRESS);
    SalesRecommendationNotifier.approvedCountOverride = new Map<Id, Integer>{ india.Id => 1, notApproved.Id => 0 };

    Assert.areEqual('No account was provided.', SalesRecommendationNotifier.manualGateMessage(null), 'null id');
    Assert.areEqual(
      'This is not a USA or Canada Sold-To branch account, so it cannot be sent to Finance.',
      SalesRecommendationNotifier.manualGateMessage(india.Id),
      'wrong country'
    );
    Assert.areEqual(
      'The account has not been approved yet, so it cannot be sent to Finance.',
      SalesRecommendationNotifier.manualGateMessage(notApproved.Id),
      'not approved'
    );
    SalesRecommendationNotifier.queueEmailOverride = new Map<String, List<String>>();
    SalesRecommendationNotifier.approvedCountOverride = new Map<Id, Integer>{ notApproved.Id => 1 };
    Assert.areEqual(
      'No Finance recipient is configured for US. Please contact your administrator.',
      SalesRecommendationNotifier.manualGateMessage(notApproved.Id),
      'no recipient'
    );
    Assert.areEqual(0, logs().size(), 'the check-only gate writes no log');
  }

  // regression: the automatic path keeps skipping a SAP-numbered account and a second approval
  @IsTest
  static void automaticPathStillSkipsSapNumberAndSecondApproval() {
    Account withNumber = insertAccount('US', 'Branch', 'BP01', '7012345');
    Account second = insertUsAccount();
    useQueue('US', Q_EMAIL_ADDRESS);
    SalesRecommendationNotifier.approvedCountOverride = new Map<Id, Integer>{ withNumber.Id => 1, second.Id => 2 };

    Integer sent;
    Test.startTest();
    sent = sendInline(new List<Id>{ withNumber.Id, second.Id });
    Test.stopTest();

    Assert.areEqual(0, sent, 'notify still sends only for a first approval without a SAP number');
    Assert.areEqual(0, logs().size(), 'skipped silently');
  }

  // ------------------------------------------------------------------ flow wiring (Account_After_Save_Sales_Recommendation)
  // The flow only enqueues the job; the job's "no finance queue" Error_Log__c (no User Matrix row exists in a test) proves
  // it ran for the account after passing the gate and the first-approval check.

  private static void approve(Account acc) {
    Test.startTest();
    update new Account(Id = acc.Id, Approval_Status__c = 'Approved');
    Test.stopTest();
  }

  // AC1: a US Sold-To Branch becoming Approved queues the job, which processes the account
  @IsTest
  static void flowQueuesTheJobWhenAUsBranchIsApproved() {
    Account acc = insertUsAccount();
    csrNone();
    // no real approval here (the status is set directly), so the one Approved request is simulated
    approvedOnce(new List<Id>{ acc.Id });

    approve(acc);

    Assert.areEqual(1, notifierJobs(), 'AC1: one job queued by the flow');
    Assert.areEqual(1, logsFor(acc.Id, NO_QUEUE_MSG), 'AC1: the job reached the recipient lookup for this account');
  }

  // AC3: Approved set without any approval request (real count 0) -> the job runs but sends nothing and logs it
  @IsTest
  static void flowJobLogsWhenApprovedWithoutAnApprovalRequest() {
    Account acc = insertUsAccount();
    csrNone();

    approve(acc);

    Assert.areEqual(1, notifierJobs(), 'one job queued by the flow');
    Assert.areEqual(1, logsFor(acc.Id, NO_APPROVAL_MSG), 'AC3: no Approved ProcessInstance, logged for the account');
    Assert.areEqual(0, logsFor(acc.Id, NO_QUEUE_MSG), 'it stopped before the recipient lookup');
  }

  // AC1: Canada
  @IsTest
  static void flowQueuesTheJobWhenACanadianBranchIsApproved() {
    Account acc = insertAccount('CA', 'Branch', 'BP01', null);
    csrNone();
    approvedOnce(new List<Id>{ acc.Id });

    approve(acc);

    Assert.areEqual(1, notifierJobs(), 'AC1: one job queued for Canada');
    Assert.areEqual(1, logsFor(acc.Id, NO_QUEUE_MSG), 'the job reached the recipient lookup');
  }

  // AC1: only a change TO Approved starts it
  @IsTest
  static void flowDoesNotRunWhenApprovalStatusIsNotChanged() {
    Account acc = insertUsAccount();

    Test.startTest();
    update new Account(Id = acc.Id, Description = 'unrelated change');
    Test.stopTest();

    Assert.areEqual(0, notifierJobs(), 'no job without an Approved change');
  }

  // AC2: AccountNumber filled -> the flow does not start it
  @IsTest
  static void flowDoesNotRunForAnAccountWithSapNumber() {
    Account acc = insertAccount('US', 'Branch', 'BP01', '7012345');

    approve(acc);

    Assert.areEqual(0, notifierJobs(), 'AC2: no job');
  }

  // AC4: India
  @IsTest
  static void flowDoesNotRunForIndia() {
    Account acc = insertAccount('IN', 'Branch', 'BP01', null);

    approve(acc);

    Assert.areEqual(0, notifierJobs(), 'AC4: no job for India');
  }

  // AC4: Entity record type
  @IsTest
  static void flowDoesNotRunForAParentEntity() {
    Account acc = insertAccount('US', 'Parent_Entity', 'BP01', null);

    approve(acc);

    Assert.areEqual(0, notifierJobs(), 'AC4: no job for an Entity');
  }

  // AC4: Ship-To only / Bill-To only
  @IsTest
  static void flowDoesNotRunForShipToOnly() {
    Account acc = insertAccount('US', 'Branch', 'BP05', null);

    approve(acc);

    Assert.areEqual(0, notifierJobs(), 'AC4: no job for BP05');
  }

  @IsTest
  static void flowDoesNotRunForBillToOnly() {
    Account acc = insertAccount('US', 'Branch', 'BP06', null);

    approve(acc);

    Assert.areEqual(0, notifierJobs(), 'AC4: no job for BP06');
  }

  // bypass: Skip_Account_Flows__c on -> no job, no email
  @IsTest
  static void flowDoesNotRunWhenAccountFlowsAreSkipped() {
    Account acc = insertUsAccount();
    insert new Flow_On_Off_Settings__c(SetupOwnerId = UserInfo.getUserId(), Skip_Account_Flows__c = true);

    approve(acc);

    Assert.areEqual(0, notifierJobs(), 'Skip_Account_Flows__c: no job');
    Assert.areEqual(0, logs().size(), 'nothing logged');
  }

  // ------------------------------------------------------------------ real approval engine

  private static Account insertEngineAccount(String country) {
    Account a = newAccount(country, 'Branch', 'BP01', null, null);
    a.Approver_1__c = userId(APPR1);
    a.Approver_2__c = userId(APPR2);
    a.Approver_3__c = userId(APPR3);
    insert a;
    return a;
  }

  private static void decide(Id accId, String approverUsername, String action) {
    List<ProcessInstanceWorkitem> items = [
      SELECT Id, ActorId
      FROM ProcessInstanceWorkitem
      WHERE ProcessInstance.TargetObjectId = :accId
    ];
    Assert.areEqual(1, items.size(), 'exactly one open work item before ' + action);
    User approver = [SELECT Id FROM User WHERE Username = :approverUsername LIMIT 1];
    Assert.areEqual(approver.Id, items[0].ActorId, 'the work item belongs to ' + approverUsername);
    System.runAs(approver) {
      Approval.ProcessWorkitemRequest req = new Approval.ProcessWorkitemRequest();
      req.setWorkitemId(items[0].Id);
      req.setAction(action);
      req.setComments('srn ' + action);
      Assert.isTrue(Approval.process(req).isSuccess(), action + ' by ' + approverUsername + ' succeeded');
    }
  }

  // AC1: the whole approval (three levels) ends in Approved and the final approval queues ONE job for the account
  @IsTest
  static void threeLevelApprovalQueuesOneRecommendationJob() {
    Account acc = insertEngineAccount('US');
    csrNone();

    Test.startTest();
    update new Account(Id = acc.Id, Approval_Status__c = SUBMITTED);
    decide(acc.Id, APPR1, 'Approve');
    decide(acc.Id, APPR2, 'Approve');
    decide(acc.Id, APPR3, 'Approve');
    Test.stopTest();

    Assert.areEqual(
      'Approved',
      [SELECT Approval_Status__c FROM Account WHERE Id = :acc.Id].Approval_Status__c,
      'precondition: fully approved'
    );
    Assert.areEqual(1, notifierJobs(), 'AC1: one job, only at the final approval (not at levels 1 and 2)');
    Assert.areEqual(1, logsFor(acc.Id, NO_QUEUE_MSG), 'AC1: the job processed this account');
  }

  // AC3: reject -> resubmit -> approve is still the FIRST Approved request: the job processes the account
  // (heavy on governor limits: two submissions and four decisions in one test)
  @IsTest
  static void rejectThenResubmitThenApproveStillQueuesTheRecommendation() {
    Account acc = insertEngineAccount('US');
    csrNone();

    Test.startTest();
    update new Account(Id = acc.Id, Approval_Status__c = SUBMITTED);
    decide(acc.Id, APPR1, 'Reject');
    update new Account(Id = acc.Id, Approval_Status__c = SUBMITTED);
    decide(acc.Id, APPR1, 'Approve');
    decide(acc.Id, APPR2, 'Approve');
    decide(acc.Id, APPR3, 'Approve');
    Test.stopTest();

    Assert.areEqual(1, notifierJobs(), 'AC3: the rejection did not start a job, the final approval did');
    Assert.areEqual(1, logsFor(acc.Id, NO_QUEUE_MSG), 'AC3: the Rejected request is not counted as an earlier approval');
  }
}