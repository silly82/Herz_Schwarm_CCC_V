using Toybox.Test;

(:test)
function sessionClock(logger) {
    var b=new Badge();
    b.limit=480;
    Test.assertEqual("2:00", b.remaining());
    b.tick=241;
    Test.assertEqual("1:00", b.remaining());
    b.tick=479;
    Test.assertEqual("0:01", b.remaining());
    b.step();
    Test.assertEqual("Zeit abgelaufen", b.message);
    return true;
}

(:test)
function resetWindow(logger) {
    var b=new Badge();
    b.phase="ready";
    b.limit=480;
    b.selected=b.names.size()-1;
    b.select();
    for(var i=0;i<15;i++) { b.step(); }
    Test.assert(b.reset);
    b.step();
    Test.assert(!b.reset);
    b.select();
    b.move(1);
    Test.assert(!b.reset);
    Test.assertEqual(0,b.selected);
    return true;
}

(:test)
function responses(logger) {
    var b=new Badge();
    b.phase="read";
    b.limit=120;
    b.tick=14;
    b.pending=7;
    b.receiveStatus([6,0,50,30,0,1,0,0,0,0,1]b);
    Test.assertEqual(7,b.pending);
    Test.assertEqual(120,b.limit);
    b.receiveStatus([7,0,50,30,0,1,0,0,0,0,1]b);
    Test.assertEqual(494,b.limit);
    Test.assert(b.offline);
    Test.assertEqual("Aktiv 30 % Auto",b.detail);
    b.tick=20;
    b.receiveStatus([7,0,50,30,0,1,0,0,0,0,0]b);
    Test.assert(!b.offline);
    Test.assertEqual(494,b.limit);
    b.pending=8;
    b.receiveStatus([8,3,50,30,0,1,0,0,0,0,0]b);
    Test.assertEqual(494,b.limit);
    Test.assertEqual("Bitte warten",b.line);
    b.receiveStatus([1,2]b);
    Test.assertEqual("idle",b.phase);
    return true;
}

(:test)
function wireCommands(logger) {
    var b=new Badge();
    var expected=[[19],[16,30],[16,50],[16,100],[18,234,53,88],[18,250,155,41],[18,17,155,121],
                  [18,36,128,229],[18,121,86,234],[17,0],[17,1],[20]];
    for(var i=0;i<expected.size();i++) {
        var cmd=b.command(255,i+1);
        Test.assertEqual(1,cmd[0]);
        Test.assertEqual(255,cmd[1]);
        Test.assertEqual(expected[i].size()+2,cmd.size());
        for(var k=0;k<expected[i].size();k++) { Test.assertEqual(expected[i][k],cmd[k+2]); }
    }
    return true;
}

(:test)
function verifyPattern(logger) {
    var b=new Badge();
    b.receiveSession([3,1,128]b);
    b.receiveSession([3,2,128]b);
    Test.assertEqual("Muster geändert",b.message);
    b.receiveSession([4,2,128]b);
    Test.assert(!b.confirmed);
    b.receiveSession([3,1,128]b);
    b.receiveSession([4,1,128]b);
    Test.assert(b.confirmed);
    return true;
}

(:test)
function invalidState(logger) {
    var b=new Badge();
    assertBad(b, [1,5,50,30,0,1,0,0,0,0,0]b);
    assertBad(b, [1,0,51,30,0,1,0,0,0,0,0]b);
    assertBad(b, [1,0,50,60,0,1,0,0,0,0,0]b);
    assertBad(b, [1,0,50,30,0,1,0,0,0,0,2]b);
    b.pending=1;
    b.receiveStatus([1,1,50,30,0,1,0,0,0,0,0]b);
    Test.assertEqual("Neu verbinden",b.message);
    return true;
}

(:testHelper)
function assertBad(b,frame) {
    b.phase="read";
    b.receiveStatus(frame);
    Test.assertEqual("idle",b.phase);
    Test.assertEqual("Statusfehler",b.message);
}
