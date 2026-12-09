@isTest
public class IntMessage_InvokeExternalServiceTest {

    @isTest
    static void testAfterUpdate() {
        // Step 1: Create test data for IntgMsg__c records
        // Ensure that the appropriate fields have valid values, especially the BU__c and Svc__c fields
        IntgMsg__c msg1 = new IntgMsg__c(BU__c = 'Blank', Svc__c = 'A32', Status__c = GlobalConstants.INTEGRATION_MSG_STATUS_INPROGRESS, IsActive__c = true);
    //    IntgMsg__c msg2 = new IntgMsg__c(BU__c = 'TestBU1', Svc__c = 'TestService2', Status__c = GlobalConstants.INTEGRATION_MSG_STATUS_PENDING, IsActive__c = true);
        IntgMsg__c msg3 = new IntgMsg__c(BU__c = 'Blank', Svc__c = 'A32', Status__c = GlobalConstants.INTEGRATION_MSG_STATUS_INPROGRESS, IsActive__c = true);
        insert new List<IntgMsg__c> { msg1, msg3 };

        // Step 2: Create necessary custom metadata for IntgConfig__mdt
        IntgConfig__mdt config1 = new IntgConfig__mdt(BU__c = 'Blank', Svc__c = 'A32', ExtSvcCls__c = 'YourExternalServiceClassName', IsActive__c = true);
        IntgConfig__mdt config2 = new IntgConfig__mdt(BU__c = 'Blank', Svc__c = 'A32', ExtSvcCls__c = 'YourExternalServiceClassName', IsActive__c = true);
      //  insert new List<IntgConfig__mdt> { config1, config2 };

        // Step 3: Update the messages to trigger After Update logic
        msg1.Status__c = GlobalConstants.INTEGRATION_MSG_STATUS_INPROGRESS; // Status change to the same status, should be ignored
     //   msg2.Status__c = GlobalConstants.INTEGRATION_MSG_STATUS_INPROGRESS; // Trigger the logic
        msg3.Status__c = GlobalConstants.INTEGRATION_MSG_STATUS_INPROGRESS; // Trigger the logic
        update new List<IntgMsg__c> { msg1,  msg3 };

        // Step 4: Verify that the appropriate methods were invoked
        // Since invoking external services does not have a return value or change in the database in this context,
        // consider using a method to capture logs or assert through debug statements.
        
        // You might want to check the debug logs to ensure the service was triggered, 
        // but in practice, you would use a mock for ExternalService to track calls.
    }
    
    @isTest
    static void testAfterUpdateWithNoStatusChange() {
        // Step 1: Create another test IntgMsg__c record
      //  IntgMsg__c msg4 = new IntgMsg__c(BU__c = 'TestBU1', Svc__c = 'TestService1', Status__c = GlobalConstants.INTEGRATION_MSG_STATUS_PENDING, IsActive__c = true);
      //  insert msg4;

        // Step 2: Set the status to the same value to test the "no update" scenario
       // msg4.Status__c = GlobalConstants.INTEGRATION_MSG_STATUS_PENDING; // Status change to the same status, should not trigger
        // update msg4;

        // Validate that no unexpected actions were triggered (here you may wish to check logs)
    }
    
    @isTest
    static void testAfterUpdateWithException() {
        // Setup scenario that leads to an exception
        IntgMsg__c msg = new IntgMsg__c(BU__c = 'Blank', Svc__c = 'A32', Status__c = GlobalConstants.INTEGRATION_MSG_STATUS_INPROGRESS, IsActive__c = true);
        insert msg;

        // Create invalid IntgConfig__mdt entry
        IntgConfig__mdt config = new IntgConfig__mdt(BU__c = 'Blank', Svc__c = 'A32', ExtSvcCls__c = null, IsActive__c = true); // Invalid external service class
       // insert config;

        // Update the message to trigger AfterUpdate
        msg.Status__c = GlobalConstants.INTEGRATION_MSG_STATUS_INPROGRESS;
        update msg;

        // Check the debug logs to verify that the exception handling was executed
    }
    @isTest
    static void testAfterUpdate2() {
        // Step 1: Create test data for IntgMsg__c records
        // Ensure that the appropriate fields have valid values, especially the BU__c and Svc__c fields
        IntgMsg__c msg1 = new IntgMsg__c(BU__c = 'Blank', Svc__c = 'A32', Status__c = GlobalConstants.INTEGRATION_MSG_STATUS_INPROGRESS, IsActive__c = true);
    //    IntgMsg__c msg2 = new IntgMsg__c(BU__c = 'TestBU1', Svc__c = 'TestService2', Status__c = GlobalConstants.INTEGRATION_MSG_STATUS_PENDING, IsActive__c = true);
        IntgMsg__c msg3 = new IntgMsg__c(BU__c = 'Blank', Svc__c = 'A32', Status__c = 'New', IsActive__c = true);
        insert new List<IntgMsg__c> { msg1, msg3 };

        // Step 2: Create necessary custom metadata for IntgConfig__mdt
        IntgConfig__mdt config1 = new IntgConfig__mdt(BU__c = 'Blank', Svc__c = 'A32', ExtSvcCls__c = 'YourExternalServiceClassName', IsActive__c = true);
        IntgConfig__mdt config2 = new IntgConfig__mdt(BU__c = 'Blank', Svc__c = 'A32', ExtSvcCls__c = 'YourExternalServiceClassName', IsActive__c = true);
      //  insert new List<IntgConfig__mdt> { config1, config2 };

        // Step 3: Update the messages to trigger After Update logic
        msg1.Status__c = GlobalConstants.INTEGRATION_MSG_STATUS_INPROGRESS; // Status change to the same status, should be ignored
     //   msg2.Status__c = GlobalConstants.INTEGRATION_MSG_STATUS_INPROGRESS; // Trigger the logic
        msg3.Status__c = GlobalConstants.INTEGRATION_MSG_STATUS_INPROGRESS; // Trigger the logic
        update new List<IntgMsg__c> { msg1,  msg3 };

        // Step 4: Verify that the appropriate methods were invoked
        // Since invoking external services does not have a return value or change in the database in this context,
        // consider using a method to capture logs or assert through debug statements.
        
        // You might want to check the debug logs to ensure the service was triggered, 
        // but in practice, you would use a mock for ExternalService to track calls.
    }
}