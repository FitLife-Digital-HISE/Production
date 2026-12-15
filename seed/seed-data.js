const API = process.argv[2] || process.env.API;
if (!API) {
  console.log("Brug: node seed/seed-data.js http://<publicIp>");
  process.exit(1);
}

async function call(method, path, body, token) {
  const res = await fetch(API + path, {
    method,
    headers: {
      "Content-Type": "application/json",
      ...(token ? { Authorization: "Bearer " + token } : {})
    },
    body: body ? JSON.stringify(body) : undefined
  });
  const text = await res.text();
  let data;
  try { data = JSON.parse(text); } catch { data = text; }
  if (!res.ok) throw new Error(`${method} ${path} -> ${res.status} ${text}`);
  return data;
}

async function createUser(user) {
  try {
    return await call("POST", "/user/api/user", user);
  } catch (e) {
    if (!e.message.includes("Email already exists")) throw e;
    return await call("GET", "/user/api/user/" + encodeURIComponent(user.email));
  }
}

async function login(email, password) {
  const data = await call("POST", "/auth/api/auth/login", { email, password });
  return data.token || data.Token || data;
}

function day(offset, hour, minute = 0) {
  const d = new Date();
  d.setUTCDate(d.getUTCDate() + offset);
  d.setUTCHours(hour, minute, 0, 0);
  return d.toISOString().slice(0, 19);
}

function date(offset) {
  return day(offset, 0).slice(0, 10);
}

const users = [
  { name: "Admin", email: "admin@fitlife.dk", telephone: "11111111", passwordHash: "Admin1234!", role: "Admin" },
  { name: "Carl Coach", email: "coach@fitlife.dk", telephone: "22222222", passwordHash: "Coach1234!", role: "Coach" },
  { name: "Sofie Hansen", email: "sofie.coach@fitlife.dk", telephone: "22223333", passwordHash: "Coach1234!", role: "Coach" },
  { name: "Mikkel Jensen", email: "mikkel.coach@fitlife.dk", telephone: "22224444", passwordHash: "Coach1234!", role: "Coach" },
  { name: "Maja Medlem", email: "member@fitlife.dk", telephone: "33333333", passwordHash: "Member1234!", role: "Member" },
  { name: "Emma Nielsen", email: "emma@fitlife.dk", telephone: "33334444", passwordHash: "Member1234!", role: "Member" },
  { name: "Lucas Pedersen", email: "lucas@fitlife.dk", telephone: "33335555", passwordHash: "Member1234!", role: "Member" },
  { name: "Ida Larsen", email: "ida@fitlife.dk", telephone: "33336666", passwordHash: "Member1234!", role: "Member" },
  { name: "Noah Andersen", email: "noah@fitlife.dk", telephone: "33337777", passwordHash: "Member1234!", role: "Member" },
  { name: "Freja Christensen", email: "freja@fitlife.dk", telephone: "33338888", passwordHash: "Member1234!", role: "Member" }
];

async function main() {
  console.log("Brugere");
  const created = {};
  for (const user of users) {
    const u = await createUser(user);
    created[user.email] = u;
    console.log(`  ${user.role.padEnd(6)} ${user.email} (id ${u.id})`);
  }
  const coaches = users.filter(u => u.role === "Coach").map(u => created[u.email].id);
  const members = users.filter(u => u.role === "Member").map(u => created[u.email].id);

  const token = await login("admin@fitlife.dk", "Admin1234!");

  console.log("Hold");
  const classTemplates = [
    ["Morgenspinning", "Hurtig start på dagen på cyklen.", "Spinning", "Studio 1", 7, 20],
    ["Styrketræning", "Holdtræning med fokus på hele kroppen.", "Styrketræning", "Studio 2", 16, 15],
    ["Yoga Flow", "Rolig yoga med fokus på smidighed og vejrtrækning.", "Yoga", "Studio 3", 18, 12],
    ["Crossfit", "Højintens træning i små hold.", "Crossfit", "Hal A", 17, 10],
    ["Pilates", "Core og stabilitet.", "Pilates", "Studio 3", 10, 12],
    ["HIIT", "Intervaltræning der får pulsen op.", "Kondition", "Studio 1", 12, 16],
    ["Boksefitness", "Teknik og kondition med handsker.", "Kampsport", "Hal A", 19, 14],
    ["Senior styrke", "Rolig styrketræning for 60+.", "Styrketræning", "Studio 2", 9, 10]
  ];
  const locations = ["FitLife Aarhus", "FitLife Odense", "FitLife Svendborg"];
  const classes = [];
  for (let i = 0; i < 12; i++) {
    const [title, description, category, studio, hour, capacity] = classTemplates[i % classTemplates.length];
    const offset = 1 + Math.floor(i / 2);
    const c = await call("POST", "/class/api/class", {
      title, description, category, studio, capacity, participants: 0,
      start: day(offset, hour), end: day(offset, hour + 1),
      location: locations[i % locations.length],
      coachId: coaches[i % coaches.length]
    }, token);
    classes.push(c);
    console.log(`  ${c.id}: ${title} ${c.start}`);
  }

  console.log("Bookinger");
  let bookings = 0;
  for (let i = 0; i < classes.length; i++) {
    for (let j = 0; j < 1 + (i % 4); j++) {
      const memberId = members[(i + j) % members.length];
      try {
        await call("POST", "/class/api/classbooking", { status: "Booked", classId: classes[i].id, memberId }, token);
        bookings++;
      } catch (e) {
        console.log("  sprunget over: " + e.message);
      }
    }
  }
  console.log(`  ${bookings} bookinger`);

  console.log("Personlig træning");
  const pts = [];
  for (let i = 0; i < members.length; i++) {
    const pt = await call("POST", "/training/api/personaltraining", {
      status: "Pending", memberId: members[i], coachId: coaches[i % coaches.length],
      daysPerWeek: 2 + (i % 3), start: date(1), end: date(90),
      location: locations[i % locations.length]
    }, token);
    if (i < 4) {
      await call("PUT", "/training/api/personaltraining/" + pt.id, {
        ...pt, status: "Accepted"
      }, token);
      pts.push(pt);
    }
    console.log(`  ${pt.id}: member ${members[i]} -> coach ${coaches[i % coaches.length]} (${i < 4 ? "Accepted" : "Pending"})`);
  }

  console.log("Træningssessioner og data");
  const exercises = [["Running", 5.2], ["Cycling", 18.4], ["Rowing", 3.1], ["Strength", 0]];
  for (let i = 0; i < pts.length; i++) {
    for (let s = 0; s < 3; s++) {
      const offset = -7 + s * 3;
      const session = await call("POST", "/training/api/trainingsession", {
        personalTrainingId: pts[i].id,
        title: ["Opstart", "Styrke og teknik", "Kondition"][s],
        description: ["Test af niveau og mål.", "Fokus på squat, dødløft og bænkpres.", "Intervaller og puls."][s],
        start: day(offset, 10), end: day(offset, 11)
      }, token);
      const [exerciseType, distance] = exercises[(i + s) % exercises.length];
      await call("POST", "/training/api/trainingdata", {
        TrainingSessionId: session.id,
        averagePulse: 120 + i * 5 + s * 4,
        weight: 60 + i * 6 - s * 0.5,
        timeOfDay: day(offset, 10, 30),
        distance, exerciseType
      }, token);
    }
    console.log(`  PT ${pts[i].id}: 3 sessioner med data`);
  }

  console.log("\nFærdig.");
}

main().catch(e => {
  console.error(e.message);
  process.exit(1);
});
