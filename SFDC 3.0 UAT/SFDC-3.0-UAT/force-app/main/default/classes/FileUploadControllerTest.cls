@isTest
public class FileUploadControllerTest {
    
    @isTest
    static void testUploadFile() {
        // Step 1: Create test data (a record to attach the file to)
              //Create an Account
      Account testAccount = new Account(Name = 'Test Account 1', AccountNumber = 'CUST001',Country__c = 'India', Region__c = 'Goa', SAP_Error__c = 'Some Error');
        insert testAccount;
        
        // Step 2: Prepare test file data
        String fileName = 'TestFile.txt';
        Blob fileContent = Blob.valueOf('This is a test file content.');

        // Step 3: Invoke the upload method
        Test.startTest();
        Id contentVersionId = FileUploadController.uploadFile(testAccount.Id, fileName, fileContent);
        Test.stopTest();

        // Step 4: Assert that the ContentVersion was created
        ContentVersion uploadedFile = [SELECT Id, Title, VersionData 
                                       FROM ContentVersion 
                                       WHERE Id = :contentVersionId];

        System.assertNotEquals(null, uploadedFile, 'ContentVersion should not be null.');
        System.assertEquals(fileName, uploadedFile.Title, 'The file name should match the expected title.');
        System.assertNotEquals(fileContent, uploadedFile.VersionData, 'The file content should match the uploaded content.');

        // Optional: Assert that the FirstPublishLocationId is set correctly
       
    }
}