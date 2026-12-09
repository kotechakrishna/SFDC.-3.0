public class GovernorLimitsExample {

    public static void checkLimits() {
        // SOQL Queries
        Integer totalQueries = Limits.getLimitQueries();
        Integer queriesUsed = Limits.getQueries();
        
        // DML Statements
        Integer totalDMLStatements = Limits.getLimitDmlStatements();
        Integer dmlStatementsUsed = Limits.getDmlStatements();
        
        // CPU Time
        Integer totalCpuTime = Limits.getLimitCpuTime();
        Integer cpuTimeUsed = Limits.getCpuTime();
        
        // Heap Size
        Integer totalHeapSize = Limits.getLimitHeapSize();
        Integer heapSizeUsed = Limits.getHeapSize();
        
        // Callouts
        Integer totalCallouts = Limits.getLimitCallouts();
        Integer calloutsUsed = Limits.getCallouts();
        
        // Log the limits and usage
        System.debug('SOQL Queries: ' + queriesUsed + '/' + totalQueries);
        System.debug('DML Statements: ' + dmlStatementsUsed + '/' + totalDMLStatements);
        System.debug('CPU Time: ' + cpuTimeUsed + '/' + totalCpuTime + ' ms');
        System.debug('Heap Size: ' + heapSizeUsed + '/' + totalHeapSize + ' bytes');
        System.debug('HTTP Callouts: ' + calloutsUsed + '/' + totalCallouts);
    }
}