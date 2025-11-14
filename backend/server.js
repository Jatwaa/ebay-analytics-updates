import express from "express";
import cors from "cors";
import browseRoutes from "./routes/browse.js";
import soldRoutes from "./routes/sold.js";
import logsRoutes from "./routes/logs.js";

const app = express();
app.use(cors());
app.use(express.json());

app.get("/api/health", (req, res) => res.json({ ok: true }));

app.use("/api/browse", browseRoutes);
app.use("/api/sold", soldRoutes);
app.use("/api/logs", logsRoutes);

const PORT = process.env.PORT || 5000;
app.listen(PORT, () => console.log(`Backend running on port ${PORT}`));
