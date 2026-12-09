// Tests for NpdRfqStatusScheduler: daily schedule registration and the hand-off to NpdRfqStatusBatch (scope size 1).
@IsTest
private class NpdRfqStatusSchedulerTest {

    @IsTest
    static void scheduleDailyRegistersTheJobWithTheDailyCronAndName() {
        Test.startTest();
        String jobId = NpdRfqStatusScheduler.scheduleDaily();
        Test.stopTest();

        Assert.isNotNull(jobId, 'The CronTrigger Id is returned');
        CronTrigger ct = [
            SELECT Id, CronExpression, State, NextFireTime, CronJobDetail.Name
            FROM CronTrigger WHERE Id = :jobId
        ];
        Assert.areEqual('0 0 2 * * ?', ct.CronExpression, 'Every day at 02:00');
        Assert.areEqual(NpdRfqStatusScheduler.CRON_DAILY, ct.CronExpression);
        Assert.areEqual('NPD RFQ Status Sync (daily)', ct.CronJobDetail.Name);
        Assert.areEqual(NpdRfqStatusScheduler.JOB_NAME, ct.CronJobDetail.Name);
        Assert.areEqual('WAITING', ct.State, 'Waiting for its first run');
        Assert.isNotNull(ct.NextFireTime, 'A next run is planned');
    }

    @IsTest
    static void executeEnqueuesTheStatusBatch() {
        Test.startTest();
        new NpdRfqStatusScheduler().execute(null);
        Test.stopTest();

        List<AsyncApexJob> jobs = [
            SELECT Id, JobType, Status, ApexClass.Name
            FROM AsyncApexJob WHERE ApexClass.Name = 'NpdRfqStatusBatch'
        ];
        Assert.areEqual(1, jobs.size(), 'The batch was enqueued once');
        Assert.areEqual('BatchApex', jobs[0].JobType);
        Assert.areEqual('Completed', jobs[0].Status, 'Nothing to process in an empty org: the batch completes');
    }

    @IsTest
    static void batchSizeIsOneOpportunityPerCallout() {
        Assert.areEqual(1, NpdRfqStatusScheduler.BATCH_SIZE, 'One CPI call per Opportunity');
    }
}