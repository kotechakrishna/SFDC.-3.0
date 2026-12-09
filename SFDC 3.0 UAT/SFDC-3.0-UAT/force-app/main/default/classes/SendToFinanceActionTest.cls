/**
 * Account UFRS-29: SendToFinanceAction, the flow bridge over SalesRecommendationNotifier.sendManual. The gate, recipients and
 * attachments are covered in SalesRecommendationNotifierTest; here only the invocable mapping (success / message per request).
 * Finance recipient and CSR come from the notifier's test hooks, and the approval count from approvedCountOverride
 * (ProcessInstance cannot be inserted in a test).
 */
@IsTest
private class SendToFinanceActionTest {
  private static final String QUEUE_EMAIL = 'finance.us@acc29sfa.invalid';

  private static Account insertAccount(String country) {
    Account a = new Account(
      Name = 'SFA Account ' + country,
      RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Branch').getRecordTypeId(),
      Country__c = country,
      Partner_Function_Grouping__c = 'BP01',
      Accout_Status__c = 'Prospect'
    );
    insert a;
    return a;
  }

  private static SendToFinanceAction.Request req(Id recordId) {
    SendToFinanceAction.Request r = new SendToFinanceAction.Request();
    r.recordId = recordId;
    return r;
  }

  private static void setHooks(Map<Id, Integer> approved) {
    SalesRecommendationNotifier.queueEmailOverride = new Map<String, List<String>>{ 'US' => new List<String>{ QUEUE_EMAIL } };
    SalesRecommendationNotifier.csrOverride = new Map<String, CSR_Contact__mdt>();
    SalesRecommendationNotifier.approvedCountOverride = approved;
  }

  @IsTest
  static void nullAndEmptyRequestListsGiveNoResults() {
    Assert.isTrue(SendToFinanceAction.send(null).isEmpty(), 'null list');
    Assert.isTrue(SendToFinanceAction.send(new List<SendToFinanceAction.Request>()).isEmpty(), 'empty list');
  }

  @IsTest
  static void successIsMappedToTheResult() {
    Account acc = insertAccount('US');
    setHooks(new Map<Id, Integer>{ acc.Id => 1 });

    List<SendToFinanceAction.Result> results;
    Test.startTest();
    results = SendToFinanceAction.send(new List<SendToFinanceAction.Request>{ req(acc.Id) });
    Test.stopTest();

    Assert.areEqual(1, results.size(), 'one result per request');
    Assert.isTrue(results[0].success, results[0].message);
    Assert.areEqual('Sent to Finance (no matching customer files found to attach).', results[0].message, 'message');
  }

  @IsTest
  static void failureIsMappedToTheResult() {
    Account acc = insertAccount('IN');
    setHooks(new Map<Id, Integer>{ acc.Id => 1 });

    List<SendToFinanceAction.Result> results;
    Test.startTest();
    results = SendToFinanceAction.send(new List<SendToFinanceAction.Request>{ req(acc.Id) });
    Test.stopTest();

    Assert.areEqual(1, results.size(), 'one result');
    Assert.isFalse(results[0].success, 'India is refused');
    Assert.isTrue(results[0].message.startsWith('This is not a USA or Canada Sold-To branch account'), results[0].message);
  }

  @IsTest
  static void notApprovedAccountIsReportedAsFailure() {
    Account acc = insertAccount('US');
    setHooks(new Map<Id, Integer>{ acc.Id => 0 });

    List<SendToFinanceAction.Result> results;
    Test.startTest();
    results = SendToFinanceAction.send(new List<SendToFinanceAction.Request>{ req(acc.Id) });
    Test.stopTest();

    Assert.isFalse(results[0].success, 'not approved');
    Assert.isTrue(results[0].message.contains('has not been approved yet'), results[0].message);
  }

  // two requests -> two results, in request order, each with its own outcome
  @IsTest
  static void twoRequestsGiveTwoResultsInOrder() {
    Account us = insertAccount('US');
    Account india = insertAccount('IN');
    setHooks(new Map<Id, Integer>{ us.Id => 1, india.Id => 1 });

    List<SendToFinanceAction.Result> results;
    Test.startTest();
    results = SendToFinanceAction.send(new List<SendToFinanceAction.Request>{ req(us.Id), req(india.Id) });
    Test.stopTest();

    Assert.areEqual(2, results.size(), 'one result per request');
    Assert.isTrue(results[0].success, 'first (US): ' + results[0].message);
    Assert.isFalse(results[1].success, 'second (India)');
  }

  // a null element or a request without a record Id never throws; it reports a failure
  @IsTest
  static void nullElementAndMissingRecordIdReportFailure() {
    setHooks(new Map<Id, Integer>());

    List<SendToFinanceAction.Result> results;
    Test.startTest();
    results = SendToFinanceAction.send(new List<SendToFinanceAction.Request>{ null, req(null) });
    Test.stopTest();

    Assert.areEqual(2, results.size(), 'a result each');
    for (SendToFinanceAction.Result r : results) {
      Assert.isFalse(r.success, 'failure');
      Assert.areEqual('No account was provided.', r.message, 'message');
    }
  }
}