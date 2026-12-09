@IsTest
private class AccountApproverServiceTest {

    private static String testCountry() {
        for (Schema.PicklistEntry e : User_Matrix__c.Country__c.getDescribe().getPicklistValues()) {
            if (e.isActive()) {
                return e.getValue();
            }
        }
        return null;
    }

    private static String testLob() {
        for (Schema.PicklistEntry e : User_Matrix__c.LOB__c.getDescribe().getPicklistValues()) {
            if (e.isActive()) {
                return e.getValue();
            }
        }
        return null;
    }

    @IsTest
    static void singleRowReturnsMatrixApprovers() {
        String country = testCountry();
        String lob = testLob();
        insert new User_Matrix__c(ObjectName__c = 'Account', LOB__c = lob, Country__c = country,
            IsActive__c = true, Approver1__c = UserInfo.getUserId(),
            Approval_Level__c = 'Single level', Approver_Type__c = 'User');

        AccountApproverService.Request req = new AccountApproverService.Request();
        req.country = country;
        req.lob = lob;

        Test.startTest();
        List<AccountApproverService.Result> results = AccountApproverService.resolve(
            new List<AccountApproverService.Request>{ req });
        Test.stopTest();

        System.assertEquals(UserInfo.getUserId(), results[0].approver1, 'Single row: Approver 1 from matrix');
        System.assertEquals(null, results[0].approver2);
        System.assertEquals(null, results[0].approver3);
    }

    @IsTest
    static void multipleRowsFallBackToManager() {
        String country = testCountry();
        String lob = testLob();
        insert new List<User_Matrix__c>{
            new User_Matrix__c(ObjectName__c = 'Account', LOB__c = lob, Country__c = country,
                IsActive__c = true, Approver1__c = UserInfo.getUserId(),
                Approval_Level__c = 'Single level', Approver_Type__c = 'User'),
            new User_Matrix__c(ObjectName__c = 'Account', LOB__c = lob, Country__c = country,
                IsActive__c = true, Approver1__c = UserInfo.getUserId(),
                Approval_Level__c = 'Single level', Approver_Type__c = 'User')
        };

        AccountApproverService.Request req = new AccountApproverService.Request();
        req.country = country;
        req.lob = lob;

        Test.startTest();
        List<AccountApproverService.Result> results = AccountApproverService.resolve(
            new List<AccountApproverService.Request>{ req });
        Test.stopTest();

        Id expectedManager = [SELECT ManagerId FROM User WHERE Id = :UserInfo.getUserId()].ManagerId;
        System.assertEquals(expectedManager, results[0].approver1, '2+ rows: falls back to manager');
        System.assertEquals(null, results[0].approver2);
        System.assertEquals(null, results[0].approver3);
    }

    @IsTest
    static void zeroRowsFallBackToManager() {
        String country = testCountry();
        String lob = testLob();

        AccountApproverService.Request req = new AccountApproverService.Request();
        req.country = country;
        req.lob = lob;

        Test.startTest();
        List<AccountApproverService.Result> results = AccountApproverService.resolve(
            new List<AccountApproverService.Request>{ req });
        Test.stopTest();

        Id expectedManager = [SELECT ManagerId FROM User WHERE Id = :UserInfo.getUserId()].ManagerId;
        System.assertEquals(expectedManager, results[0].approver1, '0 rows: falls back to manager');
    }

    @IsTest
    static void blankInputsReturnNulls() {
        AccountApproverService.Request req = new AccountApproverService.Request();
        req.country = '';
        req.lob = '';

        Test.startTest();
        List<AccountApproverService.Result> results = AccountApproverService.resolve(
            new List<AccountApproverService.Request>{ req });
        Test.stopTest();

        System.assertEquals(null, results[0].approver1, 'Blank inputs: no approver');
    }
}