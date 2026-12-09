@isTest
public class ExceptionLoggerTest {
	 
   @isTest
    static void testLogExceptionWithObject() {
        try {
            Contact con = TestDataFactory.createSampleContact();
             insert con;
        } catch (Exception e) {
            Test.startTest();
            
             ExceptionLogger.logException(e);
            ExceptionLogger.logError('className', 'methodName', 'exceptionType', 'relatedToId', 'errorMessage', true);
            
            Test.stopTest();
        }
    }
    
    @isTest
    static void testErrorLog() {
         List<Error_Log__c> errList = TestDataFactory.createSampleErrorLogList(1);
        
        Test.startTest();
        
         ExceptionLogger.logErrorList(errList);
        
        Test.stopTest();
    }

}