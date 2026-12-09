@isTest 
public class IntegrationMessageRequestProcesserTest {
    
    private static void createTestCustomMetadata() {
        List<IntgConfig__mdt> testMetadata = new List<IntgConfig__mdt>();
        
        // Creating test metadata records programmatically
        testMetadata.add(new IntgConfig__mdt(Svc__c = 'A32', BU__c = 'TestBU', ReqGenCls__c = 'IntegrationMessageRequestGenerator', IsActive__c = true));
        testMetadata.add(new IntgConfig__mdt(Svc__c = 'A32', BU__c = 'TestBU', ReqGenCls__c = 'IntegrationMessageRequestGenerator', IsActive__c = true));
        
        // Use the Metadata API to insert records. This code won't actually work in normal Apex test methods as a DML statement.
        // A test should reference metadata using the system test methods. Consider using 'Test.loadData' or runtime manipulation.
    } 
    
    @isTest
    public static void testRequestProcesser() {
        // Create test data for IntgMsg__c 
        IntgMsg__c testMsg1 = new IntgMsg__c(BU__c = 'Blank', Svc__c = 'A32',Status__c = 'Blank');
        IntgMsg__c testMsg2 = new IntgMsg__c(BU__c = 'Vehicle Loan', Svc__c = 'A32',Status__c = 'Blank');
        IntgMsg__c testMsg3 = new IntgMsg__c(BU__c = 'HL / STL', Svc__c = 'A32',Status__c = 'Blank');
        
        List<IntgMsg__c> msgList = new List<IntgMsg__c> { testMsg1, testMsg2, testMsg3 };
        insert msgList; // Regular DML for custom object records

        // Call the custom metadata creation helper function
        createTestCustomMetadata();

        // Prepare the input parameters
        Map<Id, IntgMsg__c> intgMsgMap = new Map<Id, IntgMsg__c>();
        for (IntgMsg__c msg : msgList) {
            intgMsgMap.put(msg.Id, msg);
        }
        
        List<String> serviceList = new List<String> { 'TestService1', 'TestService2' };
        List<String> buList = new List<String> { 'TestBU' };

        // Call the method to test
        Test.startTest();
        IntegrationMessageRequestProcesser.requestProcesser(intgMsgMap, serviceList, buList);
        Test.stopTest();

        // Verify the outcome
        // Implement the necessary assertions according to your expected outcome
    }
    
    @isTest
    public static void testRequestProcesserWithException() {
        Map<Id, IntgMsg__c> intgMsgMap = new Map<Id, IntgMsg__c>();

        List<String> serviceList = new List<String> { 'NonExistentService' };
        List<String> buList = new List<String> { 'NonExistentBU' };

        // Call the method expecting exception handling to be tested
        Test.startTest();
        IntegrationMessageRequestProcesser.requestProcesser(intgMsgMap, serviceList, buList);
        Test.stopTest();
        
        // Verify that exceptions were handled correctly (check logs if necessary)
    }
}